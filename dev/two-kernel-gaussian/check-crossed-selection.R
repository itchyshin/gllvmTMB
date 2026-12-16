args <- commandArgs(trailingOnly = TRUE)
fixture <- args[[1L]]
crossed <- args[[2L]]
out <- args[[3L]]
pkgload::load_all(".", compile = FALSE, quiet = TRUE)

sides <- c("left", "right")
traits <- paste0("t", seq_len(5L))
layout <- read.csv(file.path(crossed, "groups.csv"))
responses <- read.csv(file.path(fixture, "responses.csv"))
omissions <- read.csv(file.path(fixture, "omissions.csv"))
Y <- as.matrix(responses[traits])
Y[as.matrix(omissions)] <- NA_real_
kernels <- setNames(lapply(sides, function(side) {
  K <- as.matrix(read.csv(file.path(fixture, paste0(side, ".csv")), header = FALSE))
  levels <- seq_len(max(layout[[side]]))
  labels <- paste0(side, levels)
  K <- K[levels, levels]
  dimnames(K) <- list(labels, labels)
  if (side == "right") K <- K[rev(labels), rev(labels)]
  K
}), sides)
dat <- data.frame(measurement = factor(layout$measurement),
                  left_id = factor(paste0("left", layout$left)),
                  right_id = paste0("right", layout$right), Y)
formula <- traits(t1,t2,t3,t4,t5) ~ 1 +
  kernel_latent(left_id, K = kernels[["left"]], name = "left", d = 1, unique = TRUE) +
  kernel_latent(right_id, K = kernels[["right"]], name = "right", d = 1, unique = TRUE)
fit_args <- list(formula = formula, data = dat, unit = "measurement",
                 known_sigma_eps = 0.25,
                 control = gllvmTMBcontrol(se = FALSE),
                 missing = miss_control(response = "include"), silent = TRUE)
ranks <- list(left = 0:1, right = 0:1)
select <- function(criterion, folds = NULL, data = dat, grid = ranks) {
  args <- fit_args
  args$data <- data
  do.call(select_lv, c(args, list(ranks = grid, criterion = criterion, folds = folds)))
}
ic <- select("bic")
aic <- select("aic")
stopifnot(identical(aic$selected_ranks, list(left = 1L, right = 1L)),
          identical(aic$table, ic$table))
auto_ic <- do.call(gllvmTMB, c(fit_args, list(rank_candidates = ranks, rank_criterion = "bic")))
stopifnot(identical(auto_ic$select_lv$table, ic$table),
          identical(auto_ic$select_lv$selected_ranks, ic$selected_ranks),
          isTRUE(all.equal(unname(auto_ic$opt$par), unname(ic$selected_fit$opt$par), tolerance = 1e-8)))
write.csv(ic$table, file.path(out, "r-ic.csv"), row.names = FALSE)
print(ic$table)
flush.console()
cv <- select("blocked_cv", layout$left)
write.csv(cv$table, file.path(out, "r-cv.csv"), row.names = FALSE)
write.csv(cv$folds, file.path(out, "r-folds.csv"), row.names = FALSE)
print(cv$table)
flush.console()
stopifnot(ic$complete, ic$winner == 1L, nrow(ic$table) == 4L,
          all(ic$table$nobs == 98L), all(is.na(ic$table$bic_sites)),
          identical(as.integer(ic$table$npar), c(15L, 20L, 20L, 25L)),
          cv$complete, cv$winner == 1L, nrow(cv$folds) == 20L,
          all(cv$folds$n_train + cv$folds$n_held == 98L),
          all(cv$folds$groups_train == 4L), all(cv$folds$groups_held == 1L))
auto <- do.call(gllvmTMB, c(fit_args, list(rank_candidates = ranks, rank_criterion = "blocked_cv",
                                           rank_folds = layout$left)))
stopifnot(identical(auto$select_lv$table, cv$table),
          identical(auto$select_lv$folds, cv$folds),
          identical(auto$select_lv$selected_ranks, cv$selected_ranks),
          isTRUE(all.equal(unname(auto$opt$par), unname(cv$selected_fit$opt$par), tolerance = 1e-8)))
expected_error <- function(expr, message) {
  outcome <- tryCatch(expr, error = conditionMessage)
  stopifnot(is.character(outcome), grepl(message, outcome, fixed = TRUE))
}
expected_error(select("bic_sites"), "no shared site count for BIC")
expected_error(select("blocked_cv", seq_len(nrow(dat))), "whole groups of exactly one source")
diagonal <- quote(kernel_indep(left_id, K = kernels[["left"]], name = "left"))
latent_right <- quote(kernel_latent(right_id, K = kernels[["right"]], name = "right",
                                    d = 1, unique = TRUE))
for (terms in list(list(diagonal, latent_right), list(latent_right, diagonal))) {
  fixed_args <- fit_args
  fixed_args$formula[[3L]] <- call("+", call("+", 1, terms[[1L]]), terms[[2L]])
  fixed_rank <- list(right = 0:1)
  fixed_ic <- do.call(select_lv, c(fixed_args, list(ranks = fixed_rank, criterion = "bic")))
  fixed_cv <- do.call(select_lv, c(fixed_args, list(ranks = fixed_rank, criterion = "blocked_cv",
                                                  folds = layout$left)))
  stopifnot(fixed_ic$complete, fixed_cv$complete, identical(fixed_ic$selected_ranks, list(right = 0L)),
            identical(fixed_cv$selected_ranks, list(right = 0L)), all(is.na(fixed_ic$table$bic_sites)),
            max(abs(fixed_ic$table$loglik - ic$table$loglik[ic$table$left == 0L])) < 1e-6,
            max(abs(fixed_cv$folds$log_score - cv$folds$log_score[cv$folds$left == 0L])) < 1e-3)
  expected_error(do.call(select_lv, c(fixed_args, list(ranks = fixed_rank, criterion = "bic_sites"))),
                 "no shared site count for BIC")
  expected_error(do.call(select_lv, c(fixed_args, list(ranks = ranks, criterion = "bic"))),
                 "fixed at rank zero")
}
zero <- list(left = 0L, right = 0L)
held_right <- select("blocked_cv", layout$right, grid = zero)
stopifnot(held_right$complete, nrow(held_right$folds) == 4L,
          all(held_right$folds$groups_train == 3L), all(held_right$folds$groups_held == 1L))
unsupported <- dat
unsupported[layout$right == 1L & layout$left != 1L, traits] <- NA_real_
blocked <- select("blocked_cv", layout$left, unsupported, zero)
stopifnot(!blocked$complete, is.null(blocked$winner),
          any(grepl("held companion-source group", blocked$folds$message, fixed = TRUE), na.rm = TRUE))
failure_args <- fit_args
failure_args$data <- unsupported
bad_auto <- tryCatch(do.call(gllvmTMB, c(failure_args, list(rank_candidates = zero,
  rank_criterion = "blocked_cv", rank_folds = layout$left))), gllvmTMB_rank_selection_no_fit = identity)
stopifnot(inherits(bad_auto, "gllvmTMB_rank_selection_no_fit"),
          identical(bad_auto$rank_selection$table, blocked$table),
          identical(bad_auto$rank_selection$folds, blocked$folds))
cat("R_CROSSED_PUBLIC_SHORTCUT_MATCH 4 IC fits, 20 held scores, and failure controls\n")

# Export ordinary training fits built from their explicit kernel terms.
cells <- which(!is.na(Y), arr.ind = TRUE)
m_id <- cells[, 1L]
t_id <- cells[, 2L]
source_labels <- list(left = as.character(dat$left_id), right = dat$right_id)
K_observed <- lapply(sides, function(side) {
  K <- kernels[[side]]
  diag(K) <- diag(K) + 1e-8
  labels <- source_labels[[side]][m_id]
  K[labels, labels, drop = FALSE]
})
density <- function(V, x) {
  root <- chol(V)
  -sum(log(diag(root))) - (length(x) * log(2*pi) + sum(backsolve(root, x, transpose = TRUE)^2)) / 2
}
pack <- function(x) paste(formatC(as.numeric(x), digits = 17, format = "g", flag = ""), collapse = "|")
points <- lapply(seq_len(nrow(cv$folds)), function(i) {
  row <- cv$folds[i, ]
  configuration <- as.list(row[sides])
  kernel_terms <- vapply(sides, function(side) {
    argument <- if (configuration[[side]] == 0L) "" else ", d = 1, unique = TRUE"
    keyword <- if (configuration[[side]] == 0L) "kernel_indep" else "kernel_latent"
    sprintf("%s(%s_id, K = kernels[['%s']], name = '%s'%s)", keyword, side, side, side, argument)
  }, character(1L))
  native_args <- fit_args
  native_args$formula <- as.formula(paste(c("traits(t1,t2,t3,t4,t5) ~ 1", kernel_terms), collapse = " + "))
  native_args$data <- droplevels(dat[layout$left != row$fold, , drop = FALSE])
  native <- do.call(gllvmTMB, native_args)
  stopifnot(native$opt$convergence == 0L, nobs(native) == row$n_train)
  sigma <- as.numeric(native$report$sigma_eps)
  B <- lapply(sides, function(side) extract_Sigma(native, level = side, part = "total")$Sigma[traits, traits])
  mu <- native$opt$par[names(native$opt$par) == "b_fix"]
  V <- diag(sigma^2, nrow(cells))
  for (j in seq_along(sides)) V <- V + K_observed[[j]] * B[[j]][t_id, t_id]
  z <- Y[cells] - mu[t_id]
  train <- layout$left[m_id] != row$fold
  training <- as.numeric(logLik(native))
  joint <- density(V, z)
  stopifnot(abs(density(V[train, train, drop = FALSE], z[train]) - training) < 1e-7,
            abs(joint - training - row$log_score) < 1e-7)
  data.frame(row[sides], fold = row$fold, n_train = row$n_train, n_held = row$n_held,
             held_score = row$log_score, training = training, joint = joint, mean = pack(mu),
             left_cov = pack(B[[1L]]), right_cov = pack(B[[2L]]), sigma_eps = sigma)
})
write.csv(do.call(rbind, points), file.path(out, "r-training-points.csv"), row.names = FALSE)
cat("R_CROSSED_TRAINING_POINTS_MATCH", length(points), "\n")
