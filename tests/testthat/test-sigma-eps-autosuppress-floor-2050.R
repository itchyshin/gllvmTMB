## refs #2050: the sigma_eps auto-suppress pin is max(1e-3 * sd(y), 1e-6). The
## note used to say "~1/1000 of sd(y)" even when the 1e-6 floor was the value
## used. It now names the side of the max that applied.

capture_note <- function(expr) {
  msgs <- character()
  withCallingHandlers(expr, message = function(m) {
    msgs <<- c(msgs, conditionMessage(m))
    invokeRestart("muffleMessage")
  })
  ## collapse whitespace: cli wraps long lines at the console width
  gsub("[[:space:]]+", " ", paste(msgs, collapse = "\n"))
}

test_that("auto-suppress note names the 1e-6 floor when it binds (#2050)", {
  note <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 1e-6, 6.4e-7))
  expect_match(note, "absolute floor 1e-6", fixed = TRUE)
  ## format() as the note does, so scipen/digits options cannot break the match
  expect_match(note, paste0("would be ", format(signif(6.4e-10, 3))), fixed = TRUE)
  expect_false(grepl("(~1/1000 of sd(y))", note, fixed = TRUE))
})

test_that("auto-suppress note says 1/1000 of sd(y) when that is the pin (#2050)", {
  note <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 0.002, 2))
  expect_match(note, "(1/1000 of sd(y))", fixed = TRUE)
  expect_false(grepl("floor", note, fixed = TRUE))
  ## older two-argument call still works and states both parts of the rule
  note2 <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 0.01))
  expect_match(note2, "1/1000 of sd(y), floored at 1e-6", fixed = TRUE)
})

test_that("a tiny-scale per-row fit reports the floor in its note (#2050)", {
  Tn <- 4
  Lambda <- matrix(c(1, 0.5, -0.4, 0.3, 0, 0.8, 0.4, -0.2), Tn, 2)
  s <- gllvmTMB::simulate_site_trait(
    n_sites = 50, n_species = 1, n_traits = Tn, mean_species_per_site = 1,
    Lambda_B = Lambda, psi_B = c(0.20, 0.15, 0.10, 0.25),
    beta = matrix(0, Tn, 2), seed = 42
  )
  df <- s$data
  df$value <- df$value * 1e-6
  note <- capture_note(suppressWarnings(try(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2) + unique(0 + trait | site),
    data = df
  ), silent = TRUE)))
  expect_match(note, "Auto-suppressing")
  expect_match(note, "absolute floor 1e-6", fixed = TRUE)
})
