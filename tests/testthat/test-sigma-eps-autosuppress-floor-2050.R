## refs #2050: sigma_eps auto-suppress pin is 1/1000 of sd(y), with only a
## machine-epsilon guard when sd(y) is zero — not an absolute 1e-6 floor.

capture_note <- function(expr) {
  msgs <- character()
  withCallingHandlers(expr, message = function(m) {
    msgs <<- c(msgs, conditionMessage(m))
    invokeRestart("muffleMessage")
  })
  ## collapse whitespace: cli wraps long lines at the console width
  gsub("[[:space:]]+", " ", paste(msgs, collapse = "\n"))
}

test_that(".sigma_eps_autosuppress_pin scales with sd(y) (#2050)", {
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(2),
    0.002
  )
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(6.4e-7),
    6.4e-10
  )
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(0),
    sqrt(.Machine$double.eps)
  )
})

test_that("auto-suppress note reports 1/1000 of sd(y) for the scaled pin (#2050)", {
  data_sd <- 6.4e-7
  pin <- gllvmTMB:::.sigma_eps_autosuppress_pin(data_sd)
  note <- capture_note(
    gllvmTMB:::.inform_sigma_eps_autosuppress("site", pin, data_sd)
  )
  expect_match(note, "(1/1000 of sd(y))", fixed = TRUE)
  expect_match(note, paste0("Fixed at ", format(signif(pin, 3))), fixed = TRUE)
  expect_false(grepl("absolute floor", note, fixed = TRUE))
})

test_that("auto-suppress note says 1/1000 of sd(y) at ordinary scale (#2050)", {
  note <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 0.002, 2))
  expect_match(note, "(1/1000 of sd(y))", fixed = TRUE)
  expect_false(grepl("floor", note, fixed = TRUE))
  note2 <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 0.01))
  expect_match(note2, "1/1000 of sd(y)", fixed = TRUE)
})

test_that("auto-suppress note does not claim 1/1000 of sd(y) without a usable sd (#2050)", {
  for (data_sd in c(0, NA)) {
    pin <- gllvmTMB:::.sigma_eps_autosuppress_pin(data_sd)
    expect_equal(pin, sqrt(.Machine$double.eps))
    note <- capture_note(
      gllvmTMB:::.inform_sigma_eps_autosuppress("site", pin, data_sd)
    )
    expect_match(note, "a tiny number, because sd(y) is zero", fixed = TRUE)
    expect_false(grepl("1/1000", note, fixed = TRUE))
  }
})

fit_scale_issue_2050 <- function(Y, seed = 1150L) {
  set.seed(seed)
  n <- nrow(Y)
  p <- ncol(Y)
  dd <- data.frame(
    unit = factor(rep(seq_len(n), each = p)),
    trait = factor(rep(paste0("t", seq_len(p)), n)),
    value = as.vector(t(Y))
  )
  ctrl <- gllvmTMB::gllvmTMBcontrol(n_init = 1L, se = FALSE, init_jitter = 0)
  suppressWarnings(suppressMessages(
    gllvmTMB::gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = dd, trait = "trait", unit = "unit", family = gaussian(),
      silent = TRUE, control = ctrl
    )
  ))
}

test_that("Gaussian latent() fits are scale-equivariant under sigma_eps pin (#2050)", {
  skip_on_cran()
  set.seed(1150L)
  n <- 30L
  z <- stats::rnorm(n)
  L <- c(0.9, -0.4, 0.6)
  Y0 <- outer(z, L) + matrix(stats::rnorm(n * 3L, sd = 0.35), n, 3L)

  trait_sds <- function(fit) {
    sqrt(pmax(diag(fit$report$Sigma), 0))
  }
  trait_cor <- function(fit) {
    S <- fit$report$Sigma
    d <- sqrt(diag(S))
    S / outer(d, d)
  }

  f_ref <- fit_scale_issue_2050(Y0)
  expect_equal(f_ref$opt$convergence, 0L)
  sds_ref <- trait_sds(f_ref)
  cor_ref <- trait_cor(f_ref)

  for (sc in c(1e6, 1e-6)) {
    f <- fit_scale_issue_2050(Y0 * sc)
    expect_equal(f$opt$convergence, 0L)
    sds <- trait_sds(f)
    corrs <- trait_cor(f)
    expect_equal(sds / sc, sds_ref, tolerance = 0.15)
    expect_equal(corrs, cor_ref, tolerance = 0.2)
  }
})

test_that("a tiny-scale per-row fit uses sd(y)/1000 pin in its note (#2050)", {
  Tn <- 4L
  Lambda <- matrix(c(1, 0.5, -0.4, 0.3, 0, 0.8, 0.4, -0.2), Tn, 2)
  s <- gllvmTMB::simulate_site_trait(
    n_sites = 50, n_species = 1, n_traits = Tn, mean_species_per_site = 1,
    Lambda_B = Lambda, psi_B = c(0.20, 0.15, 0.10, 0.25),
    beta = matrix(0, Tn, 2), seed = 42
  )
  df <- s$data
  df$value <- df$value * 1e-6
  data_sd <- stats::sd(df$value)
  pin <- gllvmTMB:::.sigma_eps_autosuppress_pin(data_sd)
  note <- capture_note(suppressWarnings(try(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2) + unique(0 + trait | site),
    data = df
  ), silent = TRUE)))
  expect_match(note, "Auto-suppressing")
  expect_match(note, "(1/1000 of sd(y))", fixed = TRUE)
  expect_match(note, paste0("Fixed at ", format(signif(pin, 3))), fixed = TRUE)
  expect_false(grepl("absolute floor 1e-6", note, fixed = TRUE))
})
