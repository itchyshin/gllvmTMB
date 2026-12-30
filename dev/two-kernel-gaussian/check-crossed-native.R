# Run from a built gllvmTMB checkout. Give the two coevolution fixture
# directories (two-named-kernels-zero and crossed-kernel-fixed) and an output CSV.
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 3L)
fixture_dir <- normalizePath(args[[1L]])
crossed_dir <- normalizePath(args[[2L]])
output <- args[[3L]]
dll <- file.path("src", paste0("gllvmTMB", .Platform$dynlib.ext))
stopifnot(file.exists(dll))
pkgload::load_all(".", compile = FALSE, quiet = TRUE)
loaded <- getLoadedDLLs()[["gllvmTMB"]][["path"]]
hash <- unname(tools::md5sum(c(dll, loaded)))
stopifnot(!anyNA(hash), identical(hash[[1L]], hash[[2L]]))
cat(sprintf("gllvmTMB=%s DLL_MD5=%s\n",
            system2("git", "rev-parse HEAD", stdout = TRUE), hash[[1L]]))

sides <- c("left", "right")
traits <- paste0("t", seq_len(5L))
p <- length(traits)
responses <- read.csv(file.path(fixture_dir, "responses.csv"))
coordinates <- read.csv(file.path(fixture_dir, "coordinates.csv"))
omissions <- read.csv(file.path(fixture_dir, "omissions.csv"))
layout <- read.csv(file.path(crossed_dir, "groups.csv"))
Y <- as.matrix(responses[traits])
Y_measured <- Y
Y_measured[as.matrix(omissions)] <- NA_real_
stopifnot(identical(layout$measurement, seq_len(nrow(Y))),
          identical(sort(unique(layout$left)), 1:5),
          identical(sort(unique(layout$right)), 1:4),
          all(table(layout$left, layout$right) == 1L),
          sum(!is.na(Y)) == 100L, sum(!is.na(Y_measured)) == 98L,
          nrow(coordinates) == 4L, all(coordinates$sigma_eps == 0.25))

kernels <- lapply(sides, function(side) {
  K <- as.matrix(read.csv(file.path(fixture_dir, paste0(side, ".csv")), header = FALSE))
  stopifnot(max(abs(K - t(K))) < 1e-12)
  K
})

unpack <- function(value) {
  as.numeric(strsplit(value, "|", fixed = TRUE)[[1L]])
}

capture <- function(response, sigma, ranks, right_group = "measurement") {
  labels <- rownames(response)
  K_left <- kernels[[1L]][as.integer(labels), as.integer(labels), drop = FALSE]
  K_right <- kernels[[2L]][as.integer(labels), as.integer(labels), drop = FALSE]
  dimnames(K_left) <- dimnames(K_right) <- list(labels, labels)
  dat <- data.frame(measurement = factor(labels, levels = labels),
                    alternate = factor(rev(labels), levels = labels), response)
  term <- function(group, side, rank) {
    if (rank == 0L) {
      sprintf("kernel_indep(%s, K = K_%s, name = '%s')", group, side, side)
    } else {
      sprintf("kernel_latent(%s, K = K_%s, name = '%s', d = %d, unique = TRUE)",
              group, side, side, rank)
    }
  }
  form <- as.formula(paste("traits(t1, t2, t3, t4, t5) ~ 1",
                           term("measurement", "left", ranks[[1L]]),
                           term(right_group, "right", ranks[[2L]]), sep = " + "))
  tryCatch(suppressMessages(gllvmTMB(
    form, data = dat, family = gaussian(), unit = "measurement",
    cluster = "measurement", missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE), silent = TRUE, known_sigma_eps = sigma
  )), error = identity)
}

fixed_point <- function(mode, fold, point, make_ad_fun, retain_held_left = FALSE) {
  ranks <- c(point$left, point$right)
  selected <- fold == 0L | layout$left != fold
  response <- if (mode == "complete") Y else Y_measured
  response <- response[selected, , drop = FALSE]
  labels <- layout$measurement[selected]
  rownames(response) <- labels
  result <- capture(response, point$sigma_eps, ranks)
  stopifnot(inherits(result, "error"),
            conditionMessage(result) == "CAPTURE_CROSSED_NATIVE")
  input <- get(".crossed_native_inputs", envir = .GlobalEnv, inherits = FALSE)
  rm(".crossed_native_inputs", envir = .GlobalEnv)
  data <- input$data
  stopifnot(data$n_kernel_tiers == 2L, data$use_exact_pair_marginal == 0L,
            is.null(data$kernel_levels_by_tier), identical(data$kernel_rank, ranks),
            identical(data$kernel_has_latent, as.integer(ranks > 0L)),
            identical(data$kernel_has_diag, c(1L, 1L)),
            is.na(input$map$log_sigma_eps),
            abs(input$parameters$log_sigma_eps - log(point$sigma_eps)) < 1e-14,
            setequal(input$random, c(if (any(ranks > 0L)) "g_kernel", "g_kernel_diag")))

  # Inspect the measured cells before replacing the shared native grouping IDs.
  row <- data$kernel_group_id + 1L
  trait <- data$trait_id + 1L
  cell <- cbind(row, trait)
  expected <- response[cell]
  observed <- data$is_y_observed == 1L
  stopifnot(nrow(cell) == nrow(response) * p, !anyDuplicated(as.data.frame(cell)),
            identical(observed, !is.na(expected)),
            max(abs(data$y[observed] - expected[observed])) < 1e-12,
            identical(unname(data$X_fix[observed, , drop = FALSE]),
                      diag(p)[trait[observed], , drop = FALSE]))

  levels <- lapply(layout[sides], function(g) sort(unique(g[selected])))
  stopifnot(identical(levels[[2L]], 1:4))
  if (retain_held_left) levels[[1L]] <- 1:5
  counts <- lengths(levels, use.names = FALSE)
  capacity <- max(counts)
  row_ids <- lapply(seq_along(sides), function(r) {
    match(layout[[sides[[r]]]][labels[row]], levels[[r]]) - 1L
  })
  inverse <- array(0, dim = c(2L, capacity, capacity))
  log_det <- numeric(2L)
  for (r in seq_along(sides)) {
    idx <- seq_len(counts[[r]])
    K <- kernels[[r]][levels[[r]], levels[[r]], drop = FALSE] + diag(1e-8, counts[[r]])
    inverse[r, idx, idx] <- solve(K)
    log_det[[r]] <- as.numeric(determinant(K, logarithm = TRUE)$modulus)
  }
  data$n_kernel_levels <- capacity
  data$kernel_levels_by_tier <- counts
  data$kernel_group_id <- as.integer(unlist(row_ids))
  data$kernel_g_offset <- c(0L, counts[[1L]] * ranks[[1L]])
  data$kernel_diag_offset <- c(0L, counts[[1L]] * p)
  data$Ainv_kernel <- inverse
  data$log_det_A_kernel <- log_det
  input$data <- data
  input$parameters$g_kernel <- numeric(sum(counts * ranks))
  input$parameters$g_kernel_diag <- numeric(sum(counts) * p)

  loadings <- lapply(seq_along(sides), function(r) {
    loading <- matrix(unpack(point[[paste0(sides[[r]], "_loading")]]), nrow = p,
                      ncol = ranks[[r]])
    stopifnot(all(loading[upper.tri(loading)] == 0))
    loading
  })
  packed <- lapply(loadings, function(L) {
    # Native storage keeps diagonals before the below-diagonal elements.
    j <- seq_len(ncol(L))
    c(L[cbind(j, j)], L[lower.tri(L)])
  })
  trait_sds <- lapply(paste0(sides, "_sd"), function(field) unpack(point[[field]]))
  stopifnot(all(lengths(trait_sds) == p), all(unlist(trait_sds) > 0))
  fixed <- c(unpack(point$mean), unlist(packed), log(unlist(trait_sds)))
  obj <- do.call(make_ad_fun, input)
  nload <- sum(p * ranks - ranks * (ranks - 1L) / 2)
  expected_names <- rep(c("b_fix", "theta_rr_kernel", "log_sd_kernel_diag"),
                        c(p, nload, 2L * p))
  stopifnot(identical(names(obj$par), expected_names), length(fixed) == length(obj$par))
  ll <- -obj$fn(fixed)
  stopifnot(is.finite(ll), all(is.finite(obj$gr(fixed))))
  reported <- obj$report()
  for (r in seq_along(sides)) {
    loading <- loadings[[r]]
    if (ranks[[r]] > 0L) {
      stopifnot(max(abs(reported$Lambda_kernel[, seq_len(ranks[[r]]), r] -
                          drop(loading))) < 1e-12)
    }
    expected_sigma <- tcrossprod(loading) + diag(trait_sds[[r]] ^ 2)
    reported_sigma <- reported$Sigma_kernel[, , r] + diag(reported$sd_kernel_diag[, r] ^ 2)
    stopifnot(max(abs(expected_sigma - reported_sigma)) < 1e-12)
  }

  if (mode == "complete" && fold == 0L && all(ranks == 0L)) {
    # An intentional rotation of the right IDs must alter the likelihood.
    wrong <- input
    wrong$data$kernel_group_id <- as.integer(c(row_ids[[1L]],
      layout$right[c(nrow(layout), seq_len(nrow(layout) - 1L))][labels[row]] - 1L))
    wrong_obj <- do.call(make_ad_fun, wrong)
    wrong_gap <- abs(-wrong_obj$fn(fixed) - ll)
    stopifnot(abs(wrong_gap - 0.46565152) < 1e-8)

    assert_rejected <- function(modified, message) {
      error <- tryCatch(do.call(make_ad_fun, modified), error = identity)
      stopifnot(inherits(error, "error"), grepl(message, conditionMessage(error), fixed = TRUE))
    }
    malformed <- input
    malformed$data$use_exact_pair_marginal <- 1L
    assert_rejected(malformed, "exact paired marginal requires shared kernel groups")
    malformed <- input
    malformed$data$kernel_group_id[length(row) + 1L] <- counts[[2L]]
    assert_rejected(malformed, "kernel_group_id out of range")
    malformed <- input
    malformed$data$kernel_levels_by_tier <- c(5L, 6L)
    assert_rejected(malformed, "invalid source-specific kernel level count")
    malformed$data$kernel_levels_by_tier <- c(5, 4.5)
    assert_rejected(malformed, "invalid source-specific kernel level count")
    malformed <- input
    malformed$data$kernel_group_id <- malformed$data$kernel_group_id[-1L]
    assert_rejected(malformed, "invalid source-specific kernel group metadata")
    malformed <- input
    malformed$parameters$g_kernel_diag <- malformed$parameters$g_kernel_diag[-1L]
    assert_rejected(malformed, "kernel Psi parameters have wrong length")
    malformed <- input
    malformed$data$family_id_vec[] <- 1L
    assert_rejected(malformed, "source-specific kernel groups require Gaussian identity responses")
    cat(sprintf("Wrong right-group map changes likelihood by %.9g\n", wrong_gap))
  }

  data.frame(mode = mode, left = ranks[[1L]], right = ranks[[2L]], fold = fold,
             n_train = sum(observed), npar = length(obj$par), training = ll)
}

run <- function() {
  set.seed(1215)
  make_ad_fun <- TMB::MakeADFun
  trace("MakeADFun", where = asNamespace("TMB"), print = FALSE,
        tracer = quote({
          assign(".crossed_native_inputs",
                 list(data = data, parameters = parameters, map = map,
                      random = random, DLL = DLL, silent = TRUE), envir = .GlobalEnv)
          stop("CAPTURE_CROSSED_NATIVE")
        }))
  on.exit(untrace("MakeADFun", where = asNamespace("TMB")), add = TRUE)

  rownames(Y) <- layout$measurement
  boundary <- capture(Y, 0.25, c(0L, 1L), right_group = "alternate")
  stopifnot(inherits(boundary, "error"),
            grepl("Multi-kernel first wave requires all", conditionMessage(boundary), fixed = TRUE))

  keys <- c("mode", "left", "right", "fold")
  key <- function(df) do.call(paste, df[keys])
  reference <- read.csv(file.path(crossed_dir, "reference.csv"))
  stopifnot(nrow(reference) == 48L, !anyDuplicated(key(reference)))
  rows <- lapply(seq_len(nrow(reference)), function(i) {
    target <- reference[i, ]
    point <- coordinates[coordinates$left == target$left &
                           coordinates$right == target$right, ]
    stopifnot(nrow(point) == 1L)
    fixed_point(target$mode, target$fold, point, make_ad_fun)
  })
  results <- do.call(rbind, rows)
  joint <- results[results$fold == 0L, ]
  joint_for_row <- match(key(transform(results, fold = 0L)), key(joint))
  results$held <- joint$training[joint_for_row] - results$training

  # Leaving a held group in the precision with no observations integrates to
  # the same likelihood as dropping that group before forming the precision.
  full_precision <- fixed_point("measured", 2L, coordinates[4L, ], make_ad_fun,
                                retain_held_left = TRUE)
  stopifnot(abs(full_precision$training - results$training[
    match(key(full_precision), key(results))
  ]) < 1e-9)

  julia <- read.csv(file.path(crossed_dir, "julia.csv"))
  stopifnot(!anyDuplicated(key(julia)), setequal(key(results), key(julia)))
  julia <- julia[match(key(results), key(julia)), ]
  stopifnot(identical(key(results), key(reference)),
            identical(results$n_train, reference$n_train),
            identical(results$npar, reference$npar),
            identical(results$n_train, julia$n_train),
            identical(results$npar, julia$npar))
  dense_max <- max(abs(results$training - reference$training))
  held_max <- max(abs(results$held - reference$held))
  julia_max <- max(abs(results$training - julia$training))
  stopifnot(max(dense_max, held_max, julia_max) < 1e-9)
  write.csv(results, output, row.names = FALSE)
  cat(sprintf("CROSSED_KERNEL_R_PASS rows=%d dense_max=%.9g held_max=%.9g julia_max=%.9g\n",
              nrow(results), dense_max, held_max, julia_max))
}
run()
