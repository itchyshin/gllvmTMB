# Private G43d fitted-fixture driver. Run from the gllvmTMB package root.
args <- commandArgs(TRUE)
stopifnot(length(args) %in% 4:5)
fixture <- args[[1L]]
input <- args[[2L]]
out <- args[[3L]]
mode <- match.arg(args[[4L]], c("grid", "shortcut", "replay", "failed", "refusal", "fixed_points"))
stopifnot((mode == "fixed_points") == (length(args) == 5L))
dir.create(out, recursive = TRUE, showWarnings = FALSE)
pkgload::load_all(".", compile = FALSE, recompile = FALSE, quiet = TRUE)

fixture_groups <- read.csv(file.path(fixture, "responses.csv"))
labels <- fixture_groups$group
folds <- fixture_groups$fold
traits <- paste0("t", 1:5)
kernel <- function(name) {
  K <- as.matrix(read.csv(file.path(fixture, paste0(name, ".csv")), header = FALSE))
  dimnames(K) <- list(labels, labels)
  K
}
left <- kernel("left")
right <- kernel("right")
response <- read.csv(input)[seq_along(labels), traits]
response$t1[2L] <- NA_integer_
response$t4[13L] <- NA_integer_
response$group <- factor(labels, levels = labels)
model <- traits(t1, t2, t3, t4, t5) ~ 1 +
  kernel_latent(group, K = left, name = "left", unique = TRUE) +
  kernel_latent(group, K = right, name = "right", unique = TRUE)
ranks <- list(left = 0:1, right = 0:1)
control <- gllvmTMBcontrol(se = FALSE)
missing <- miss_control(response = "include")
run <- function(data = response, grid = ranks, formula = model, ...) {
  select_lv(formula, data, family = poisson(), unit = "group", cluster = "group",
            ranks = grid, criterion = "blocked_cv", folds = folds,
            missing = missing, control = control, silent = TRUE, ...)
}
pack <- function(x) paste(sprintf("%.17g", as.vector(x)), collapse = "|")
set.seed(4315)
if (mode == "grid") {
  selected <- run()
  print(selected$table)
  print(selected$folds)
  print(selected$selected_ranks)
  write.csv(selected$table, file.path(out, "r-grid.csv"), row.names = FALSE)
  write.csv(selected$folds, file.path(out, "r-folds.csv"), row.names = FALSE)
  saveRDS(list(table = selected$table, folds = selected$folds, complete = selected$complete,
               selected_ranks = selected$selected_ranks, refit_message = selected$refit_message,
               refit_par = selected$selected_fit$opt$par,
               refit_nobs = if (!is.null(selected$selected_fit)) nobs(selected$selected_fit)),
          file.path(out, "r-grid-summary.rds"))
  stopifnot(nrow(selected$table) == 4L, nrow(selected$folds) == 16L,
            identical(selected$folds$n_train, rep(c(74L, 73L, 74L, 73L), 4L)),
            identical(selected$folds$n_held, rep(c(24L, 25L, 24L, 25L), 4L)),
            all(selected$folds$groups_train == 15L),
            all(selected$folds$groups_held == 5L),
            identical(is.na(selected$folds$message), is.finite(selected$folds$log_score)))
  if (selected$complete) {
    stopifnot(inherits(selected$selected_fit, "gllvmTMB"), nobs(selected$selected_fit) == 98L,
              !any(names(selected$selected_fit$opt$par) == "log_sigma_eps"))
  } else {
    stopifnot(is.null(selected$winner), is.null(selected$selected_fit))
  }
  cat("R GRID", sum(is.finite(selected$folds$log_score)), "/ 16 held scores\n")
}

if (mode == "shortcut") {
  expected <- readRDS(file.path(out, "r-grid-summary.rds"))
  fit <- tryCatch(
    gllvmTMB(model, response, family = poisson(), unit = "group", cluster = "group",
             rank_candidates = ranks, rank_criterion = "blocked_cv", rank_folds = folds,
             missing = missing, control = control, silent = TRUE),
    gllvmTMB_rank_selection_no_fit = identity
  )
  if (expected$complete) {
    stopifnot(inherits(fit, "gllvmTMB"),
              identical(fit$opt$par, expected$refit_par),
              identical(nobs(fit), expected$refit_nobs))
    selection <- fit$select_lv
  } else {
    stopifnot(inherits(fit, "gllvmTMB_rank_selection_no_fit"))
    selection <- fit$rank_selection
  }
  stopifnot(identical(selection$table, expected$table),
            identical(selection$folds, expected$folds),
            identical(selection$complete, expected$complete),
            identical(selection$selected_ranks, expected$selected_ranks),
            identical(selection$refit_message, expected$refit_message))
  cat("R shortcut reproduced explicit selection and refit outcome\n")
}

if (mode == "replay") {
  expected <- readRDS(file.path(out, "r-grid-summary.rds"))
  terms <- gllvmTMB:::.lv_rank_terms(model, length(traits))
  point <- function(entry) {
    train <- folds != entry$fold
    formula <- gllvmTMB:::.lv_rank_formula(model, terms, as.list(entry[c("left", "right")]))
    fit <- tryCatch(
      gllvmTMB(formula, droplevels(response[train, ]), family = poisson(), unit = "group",
               cluster = "group", missing = missing, control = control, silent = TRUE),
      error = identity
    )
    if (!is.finite(entry$log_score)) return(NULL)
    stopifnot(inherits(fit, "gllvmTMB"), fit$opt$convergence == 0L, nobs(fit) == entry$n_train,
              !any(names(fit$opt$par) == "log_sigma_eps"))
    shape <- function(source) {
      extract_Sigma(fit, level = source, part = "total",
                    link_residual = "none")$Sigma[traits, traits]
    }
    left_shape <- shape("left")
    right_shape <- shape("right")
    if (entry$left == 0L) stopifnot(all(left_shape[row(left_shape) != col(left_shape)] == 0))
    if (entry$right == 0L) stopifnot(all(right_shape[row(right_shape) != col(right_shape)] == 0))
    ll <- logLik(fit)
    stopifnot(attr(ll, "df") == length(traits) * (3L + entry$left + entry$right))
    data.frame(source = "r", left = entry$left, right = entry$right, fold = entry$fold,
               nobs = nobs(fit), loglik = sprintf("%.17g", as.numeric(ll)),
               held = sprintf("%.17g", entry$log_score),
               beta = pack(fit$opt$par[names(fit$opt$par) == "b_fix"]),
               left_cov = pack(left_shape), right_cov = pack(right_shape))
  }
  points <- do.call(rbind, lapply(seq_len(nrow(expected$folds)), function(i) point(expected$folds[i, ])))
  stopifnot(nrow(points) == sum(is.finite(expected$folds$log_score)))
  write.csv(points, file.path(out, "r-points.csv"), row.names = FALSE)
  cat("R replay exported", nrow(points), "native training points for independent scoring\n")
}

if (mode == "failed") {
  invalid <- response
  invalid[folds != 1L, "t1"] <- 0L
  grid <- list(left = 0L, right = 0L)
  selection <- run(invalid, grid)
  print(selection$folds)
  failed <- selection$folds[selection$folds$fold == 1L, ]
  stopifnot(nrow(selection$folds) == 4L, !selection$complete,
            is.null(selection$winner), is.null(selection$selected_ranks),
            is.null(selection$selected_fit), is.na(failed$log_score),
            failed$n_train == 74L, failed$n_held == 24L,
            grepl("positive count for every trait", failed$message, fixed = TRUE),
            any(is.finite(selection$folds$log_score)))
  write.csv(selection$folds, file.path(out, "r-failed-fold.csv"), row.names = FALSE)
  cat("R failed required fold retained and winner withheld\n")
}

if (mode == "refusal") {
  refuses <- function(expr, text) {
    stopped <- tryCatch(force(expr), error = identity)
    stopifnot(inherits(stopped, "error"), grepl(text, conditionMessage(stopped), fixed = TRUE))
  }
  refuses(run(known_sigma_eps = .25), "cannot use known_sigma_eps")
  refuses(run(grid = list(left = 0:2, right = 0L)), "ranks zero or one")
  refuses(run(formula = update(model, . ~ . + group)), "trait intercepts")
  repeated <- response
  repeated$group[20L] <- repeated$group[19L]
  refuses(run(repeated), "one row per unit")
  crossed <- response
  crossed$other <- crossed$group
  crossed_model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE) +
    kernel_latent(other, K = right, name = "right", unique = TRUE)
  refuses(run(crossed, formula = crossed_model), "same unit grouping")
  no_diagonal <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(group, K = left, name = "left") +
    kernel_latent(group, K = right, name = "right", unique = TRUE)
  refuses(run(grid = list(left = 1L, right = 1L), formula = no_diagonal), "trait-specific variances")
  refuses(
    select_lv(model, response, family = nbinom2(), unit = "group", cluster = "group",
              ranks = ranks, criterion = "blocked_cv", folds = folds,
              missing = missing, control = control, silent = TRUE),
    "NB2 blocked CV currently requires trait intercepts"
  )
  cat("R blocked pilot rejected out-of-scope formulas and family\n")
}

if (mode == "fixed_points") {
  points <- read.csv(args[[5L]])
  values <- as.matrix(response[traits])
  cells <- which(!is.na(values), arr.ind = TRUE)
  y <- values[cells]
  unpack <- function(x) as.numeric(strsplit(x, "|", fixed = TRUE)[[1L]])
  k_left <- (left + diag(1e-8, nrow(left)))[cells[, 1L], cells[, 1L]]
  k_right <- (right + diag(1e-8, nrow(right)))[cells[, 1L], cells[, 1L]]
  laplace <- gllvmTMB:::.lv_poisson_laplace
  evaluate <- function(entry) {
    train <- folds[cells[, 1L]] != entry$fold
    stopifnot(sum(train) == entry$nobs)
    trait <- cells[, 2L]
    mean <- unpack(entry$beta)[trait]
    left_cov <- matrix(unpack(entry$left_cov), length(traits))[trait, trait]
    right_cov <- matrix(unpack(entry$right_cov), length(traits))[trait, trait]
    covariance <- k_left * left_cov + k_right * right_cov
    train_ll <- laplace(y[train], mean[train], covariance[train, train])
    held <- laplace(y, mean, covariance) - train_ll
    data.frame(source = entry$source, left = entry$left, right = entry$right, fold = entry$fold,
               train_gap = abs(train_ll - entry$loglik), held_gap = abs(held - entry$held))
  }
  comparison <- do.call(rbind, lapply(seq_len(nrow(points)), function(i) evaluate(points[i, ])))
  write.csv(comparison, file.path(out, "r-fixed-points.csv"), row.names = FALSE)
  stopifnot(nrow(comparison) == nrow(points), nrow(points) > 0L,
            all(comparison$train_gap < 1e-6), all(comparison$held_gap < 1e-6))
  cat("R score at saved coordinates:", nrow(comparison), "points, max train gap",
      max(comparison$train_gap), "and max held gap", max(comparison$held_gap), "\n")
}
