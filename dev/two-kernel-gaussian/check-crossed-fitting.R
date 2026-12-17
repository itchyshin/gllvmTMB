# Run from a source checkout with the verified native library in src/.
# Arguments are the two coevolution fixture directories, an output CSV and
# either "fixed" (no outer fits) or "fit" (small explicit fits).
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 4L, args[[4L]] %in% c("fixed", "fit"))
fixture <- normalizePath(args[[1L]])
crossed <- normalizePath(args[[2L]])
dll <- file.path("src", paste0("gllvmTMB", .Platform$dynlib.ext))
stopifnot(file.exists(dll))
pkgload::load_all(".", compile = FALSE, quiet = TRUE)
hash <- unname(tools::md5sum(c(dll, getLoadedDLLs()[["gllvmTMB"]][["path"]])))
stopifnot(!anyNA(hash), identical(hash[[1L]], hash[[2L]]))
cat(sprintf("gllvmTMB=%s DLL_MD5=%s\n",
            system2("git", "rev-parse HEAD", stdout = TRUE), hash[[1L]]))

sides <- c("left", "right")
traits <- paste0("t", seq_len(5L))
p <- length(traits)
layout <- read.csv(file.path(crossed, "groups.csv"))
points <- read.csv(file.path(fixture, "coordinates.csv"))
responses <- read.csv(file.path(fixture, "responses.csv"))
omissions <- read.csv(file.path(fixture, "omissions.csv"))
Y <- as.matrix(responses[traits])
Y_measured <- Y
Y_measured[as.matrix(omissions)] <- NA_real_
stopifnot(identical(layout$measurement, seq_len(nrow(Y))),
          all(table(layout$left, layout$right) == 1L),
          sum(!is.na(Y)) == 100L, sum(!is.na(Y_measured)) == 98L)
kernels <- setNames(lapply(sides, function(side) {
  K <- as.matrix(read.csv(file.path(fixture, paste0(side, ".csv")), header = FALSE))
  levels <- seq_len(max(layout[[side]]))
  labels <- paste0(side, levels)
  K <- K[levels, levels]
  dimnames(K) <- list(labels, labels)
  if (side == "right") K <- K[rev(labels), rev(labels)]
  K
}), sides)

fit_args <- function(point, mode, fold = 0L, explicit_cluster = FALSE) {
  keep <- fold == 0L | layout$left != fold
  response <- if (mode == "complete") Y else Y_measured
  ids <- layout[keep, ]
  dat <- data.frame(
    measurement = factor(ids$measurement),
    left_id = factor(paste0("left", ids$left), levels = rownames(kernels$left)),
    right_id = paste0("right", ids$right),
    response[keep, , drop = FALSE]
  )
  make_term <- function(side) {
    if (point[[side]] == 0L) {
      sprintf("kernel_indep(%s_id, K = kernels[['%s']], name = '%s')", side, side, side)
    } else {
      sprintf("kernel_latent(%s_id, K = kernels[['%s']], name = '%s', d = %d, unique = TRUE)",
              side, side, side, point[[side]])
    }
  }
  formula <- as.formula(paste("traits(t1, t2, t3, t4, t5) ~ 1",
                              make_term("left"), make_term("right"), sep = " + "))
  args <- list(formula = formula, data = dat, unit = "measurement", family = gaussian(),
               known_sigma_eps = point$sigma_eps, missing = miss_control(response = "include"),
               control = gllvmTMBcontrol(se = FALSE), silent = TRUE)
  if (explicit_cluster) args$cluster <- "left_id"
  args
}

compare_payload <- function(tmb, args, ranks) {
  row <- tmb$site_id + 1L
  trait <- tmb$trait_id + 1L
  dat <- args$data
  cell <- as.matrix(dat[traits])[cbind(row, trait)]
  obs <- tmb$is_y_observed == 1L
  counts <- unname(vapply(c("left_id", "right_id"), function(col) {
    length(unique(dat[[col]]))
  }, integer(1L)))
  stopifnot(tmb$n_kernel_tiers == 2L, tmb$use_exact_pair_marginal == 0L,
            identical(tmb$kernel_rank, ranks),
            identical(tmb$kernel_has_diag, c(1L, 1L)),
            identical(tmb$kernel_has_latent, as.integer(ranks > 0L)),
            identical(tmb$kernel_levels_by_tier, counts),
            identical(tmb$kernel_g_offset, c(0L, counts[[1L]] * ranks[[1L]])),
            identical(tmb$kernel_diag_offset, c(0L, counts[[1L]] * p)),
            identical(tmb$kernel_logsd_offset, c(0L, p)),
            nrow(dat) * p == length(obs), identical(obs, !is.na(cell)),
            max(abs(tmb$y[obs] - cell[obs])) < 1e-12,
            identical(unname(tmb$X_fix[obs, , drop = FALSE]),
                      diag(p)[trait[obs], , drop = FALSE]))
  ids <- matrix(tmb$kernel_group_id + 1L, ncol = 2L)
  aligned <- lapply(seq_along(sides), function(r) {
    group <- droplevels(as.factor(dat[[paste0(sides[[r]], "_id")]]))
    labels <- levels(group)
    idx <- seq_along(labels)
    K <- kernels[[r]][labels, labels] + diag(1e-8, length(labels))
    stopifnot(identical(ids[, r], as.integer(group)[row]),
              max(abs(tmb$Ainv_kernel[r, idx, idx] - solve(K))) < 1e-11,
              abs(tmb$log_det_A_kernel[r] - as.numeric(determinant(K)$modulus)) < 1e-11)
    K[ids[obs, r], ids[obs, r], drop = FALSE]
  })
  list(kernel = aligned, obs = obs, trait = trait[obs], response = cell[obs])
}

log_density <- function(cell, means, sigma, Sigma) {
  V <- diag(sigma ^ 2, length(cell$response))
  for (r in seq_along(Sigma)) {
    V <- V + cell$kernel[[r]] * Sigma[[r]][cell$trait, cell$trait]
  }
  U <- chol(V)
  q <- forwardsolve(t(U), cell$response - means[cell$trait])
  -0.5 * (length(q) * log(2 * pi) + 2 * sum(log(diag(U))) + sum(q ^ 2))
}

point_parts <- function(point, ranks) {
  parse_vector <- function(x) as.numeric(strsplit(x, "|", fixed = TRUE)[[1L]])
  means <- parse_vector(point$mean)
  loadings <- lapply(seq_along(sides), function(r) {
    matrix(parse_vector(point[[paste0(sides[[r]], "_loading")]]), p, ranks[[r]])
  })
  sds <- lapply(sides, function(side) parse_vector(point[[paste0(side, "_sd")]]))
  packed <- lapply(loadings, function(L) c(diag(L), L[lower.tri(L)]))
  list(means = means, parameters = c(means, unlist(packed), log(unlist(sds))),
       Sigma = Map(function(L, sd) tcrossprod(L) + diag(sd ^ 2), loadings, sds))
}

capture_input <- function(args) {
  error <- tryCatch(suppressMessages(do.call(gllvmTMB, args)), error = identity)
  if (!exists(".crossed_public_input", .GlobalEnv, inherits = FALSE)) stop(error)
  stopifnot(inherits(error, "error"), conditionMessage(error) == "CAPTURE_CROSSED_FITTER")
  out <- get(".crossed_public_input", .GlobalEnv)
  rm(".crossed_public_input", envir = .GlobalEnv)
  out
}

keep_trace <- function() {
  trace("MakeADFun", where = asNamespace("TMB"), print = FALSE,
        tracer = quote({
          assign(".crossed_public_input",
                 list(data = data, parameters = parameters, random = random,
                      map = map, DLL = DLL, silent = TRUE), envir = .GlobalEnv)
          stop("CAPTURE_CROSSED_FITTER")
        }))
}

run_fixed <- function() {
  make_ad_fun <- TMB::MakeADFun
  keep_trace()
  on.exit(untrace("MakeADFun", where = asNamespace("TMB")))
  reference <- read.csv(file.path(crossed, "reference.csv"))
  stopifnot(nrow(reference) == 48L)
  outputs <- lapply(seq_len(nrow(reference)), function(i) {
    target <- reference[i, ]
    point <- points[points$left == target$left & points$right == target$right, ]
    ranks <- c(point$left, point$right)
    args <- fit_args(point, target$mode, target$fold, explicit_cluster = i %% 2L == 0L)
    input <- capture_input(args)
    cell <- compare_payload(input$data, args, ranks)
    parts <- point_parts(point, ranks)
    obj <- do.call(make_ad_fun, input)
    counts <- input$data$kernel_levels_by_tier
    stopifnot(length(input$parameters$g_kernel) == sum(counts * ranks),
              length(input$parameters$g_kernel_diag) == sum(counts) * p,
              is.na(input$map$log_sigma_eps), input$parameters$log_sigma_eps == log(point$sigma_eps),
              length(obj$par) == target$npar, sum(cell$obs) == target$n_train)
    ll <- -obj$fn(parts$parameters)
    stopifnot(abs(ll - log_density(cell, parts$means, point$sigma_eps, parts$Sigma)) < 1e-9,
              all(is.finite(obj$gr(parts$parameters))))
    ll
  })
  result <- transform(reference, native = unlist(outputs))
  error <- max(abs(result$native - reference$training))
  stopifnot(error < 1e-9)
  point <- points[points$left == 1L & points$right == 0L, ]
  wide <- fit_args(point, "measured")
  long <- wide
  rows <- rep(seq_len(nrow(wide$data)), each = p)
  long$data <- wide$data[rows, c("measurement", "left_id", "right_id")]
  long$data$trait <- factor(rep(traits, nrow(wide$data)), levels = traits)
  long$data$value <- as.vector(t(as.matrix(wide$data[traits])))
  long$formula <- update(wide$formula, value ~ 0 + trait + . - 1)
  long$trait <- "trait"
  input <- capture_input(long)
  compare_payload(input$data, wide, c(1L, 0L))
  obj <- do.call(make_ad_fun, input)
  long_ll <- -obj$fn(point_parts(point, c(1L, 0L))$parameters)
  stopifnot(abs(long_ll - result$native[
    result$mode == "measured" & result$fold == 0L & result$left == 1L & result$right == 0L
  ]) < 1e-9)
  write.csv(result, args[[3L]], row.names = FALSE)
  cat(sprintf("CROSSED_KERNEL_R_PUBLIC_FIXED_PASS rows=%d long=1 max_dense=%.9g\n",
              nrow(result), error))
}

run_fits <- function() {
  result <- lapply(list(c("complete", 1L), c("measured", 2L)), function(test) {
    mode <- test[[1L]]
    point <- points[as.integer(test[[2L]]), ]
    ranks <- c(point$left, point$right)
    args <- fit_args(point, mode)
    fit <- suppressMessages(do.call(gllvmTMB, args))
    cell <- compare_payload(fit$tmb_data, args, ranks)
    Sigma <- lapply(sides, function(side) {
      suppressMessages(extract_Sigma(fit, level = side, part = "total")$Sigma)
    })
    fit_ll <- as.numeric(logLik(fit))
    dense_ll <- log_density(cell, unname(fit$opt$par[names(fit$opt$par) == "b_fix"]),
                            point$sigma_eps, Sigma)
    stopifnot(fit$opt$convergence == 0L, abs(fit_ll - dense_ll) < 1e-7,
              identical(as.character(fit$kernel_levels$group), c("left_id", "right_id")),
              identical(names(fit$kernel_matrices), sides),
              identical(vapply(fit$kernel_matrices, nrow, integer(1L)), c(left = 5L, right = 4L)),
              length(fitted(fit)$est) == length(fit$tmb_data$y),
              all(is.finite(fitted(fit)$est)),
              identical(fitted(fit)$est, predict(fit)$est))
    data.frame(mode = mode, left = point$left, right = point$right,
               n = sum(cell$obs), logLik = fit_ll, dense_gap = abs(fit_ll - dense_ll))
  })

  expect_rejection <- function(args, class, message = NULL) {
    result <- tryCatch(suppressMessages(do.call(gllvmTMB, args)), error = identity)
    if (!inherits(result, class) ||
        (!is.null(message) && !grepl(message, conditionMessage(result), fixed = TRUE))) {
      stop(result)
    }
  }
  baseline <- fit_args(points[1L, ], "complete")
  for (sigma in list(NULL, 0)) {
    modified <- baseline
    modified$known_sigma_eps <- sigma
    expect_rejection(modified, "gllvmTMB_crossed_kernel_unsupported")
  }
  modified <- baseline
  modified$REML <- TRUE
  expect_rejection(modified, "gllvmTMB_crossed_kernel_unsupported")
  modified <- baseline
  modified$family <- poisson()
  modified$data[traits] <- lapply(modified$data[traits], function(y) round(abs(y)))
  expect_rejection(modified, "error", "known_sigma_eps` requires Gaussian responses")
  modified <- baseline
  modified$data$right_id[1L] <- NA_character_
  expect_rejection(modified, "gllvmTMB_crossed_kernel_grouping")
  modified$data$right_id <- as.character(modified$data$left_id)
  expect_rejection(modified, "gllvmTMB_crossed_kernel_grouping")
  modified <- baseline
  modified$formula[[3L]][[3L]][[2L]] <- quote(I(right_id))
  expect_rejection(modified, "gllvmTMB_crossed_kernel_unsupported")
  modified <- fit_args(transform(points[2L, ], right = 2L), "complete")
  expect_rejection(modified, "gllvmTMB_crossed_kernel_unsupported")

  result <- do.call(rbind, result)
  write.csv(result, args[[3L]], row.names = FALSE)
  cat(sprintf("CROSSED_KERNEL_R_PUBLIC_FIT_PASS rows=%d dense_gap=%.9g\n",
              nrow(result), max(result$dense_gap)))
}

set.seed(1215)
if (args[[4L]] == "fixed") run_fixed() else run_fits()
