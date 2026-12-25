## #1580: the per-trait link-residual list in the extract_Sigma() and
## extract_Omega() notes must show one trait per line. extract_Sigma() used to
## print it as one wrapped paragraph.

fit_1580_binary <- function(p) {
  set.seed(1L)
  n <- 40L
  z <- rnorm(n)
  d <- expand.grid(
    unit = factor(seq_len(n)),
    trait = factor(paste0("t", seq_len(p))),
    KEEP.OUT.ATTRS = FALSE
  )
  d$value <- rbinom(nrow(d), 1L, plogis(0.8 * z[as.integer(d$unit)]))
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d,
    trait = "trait",
    unit = "unit",
    family = binomial(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
}

note_lines <- function(x) unlist(strsplit(x, "\n", fixed = TRUE))

test_that("#1580 link-residual notes list one trait per line", {
  fit <- fit_1580_binary(4L)

  ## Printed message.
  msgs <- testthat::capture_messages(
    sigma <- extract_Sigma(fit, level = "unit", link_residual = "auto")
  )
  msg <- grep("link-implicit residual", msgs, fixed = TRUE, value = TRUE)
  expect_length(msg, 1L)
  printed <- note_lines(cli::ansi_strip(msg))
  expect_length(printed, 5L)
  expect_match(printed[1L], "diag\\(Sigma\\):$")
  for (i in 1:4) {
    expect_match(
      printed[i + 1L],
      sprintf("^\\S+ t%d \\(binomial\\): 3\\.290$", i)
    )
  }

  ## Returned notes. extract_Omega() returns its note and prints nothing.
  expect_identical(
    note_lines(sigma$note),
    c(
      "Added per-trait link-implicit residual variance to diag(Sigma):",
      sprintf("  - t%d (binomial): 3.290", 1:4)
    )
  )
  expect_no_message(
    omega <- extract_Omega(fit, link_residual = "auto")
  )
  expect_identical(
    note_lines(omega$note),
    c(
      "Added per-trait link-implicit residual variance to diag(Omega):",
      sprintf("  - t%d: 3.290", 1:4)
    )
  )
})
