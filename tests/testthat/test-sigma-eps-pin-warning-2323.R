## #2323, #2324: warn, without changing the fit, when the fixed sigma_eps is
## large next to a trait's own spread.

pin_data_2323 <- function(shift = rep(0, 4), exponentiate = FALSE) {
  set.seed(11)
  p <- 4L
  n <- 100L
  z <- rnorm(n)
  E <- outer(c(.8, .6, -.5, .7), z) + matrix(rnorm(p * n, 0, .5), p, n)
  E[4, ] <- 0.1 * E[4, ]
  E <- E + shift
  data.frame(
    site = factor(rep(seq_len(n), each = p)),
    trait = factor(rep(paste0("t", seq_len(p)), n)),
    value = as.vector(if (exponentiate) exp(E) else E)
  )
}

pin_warnings_2323 <- function(data, family = gaussian()) {
  warned <- list()
  suppressMessages(withCallingHandlers(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 1),
      data = data, unit = "site", trait = "trait", family = family
    ),
    gllvmTMB_sigma_eps_pin_large = function(w) {
      warned[[length(warned) + 1L]] <<- conditionMessage(w)
      invokeRestart("muffleWarning")
    }
  ))
  unlist(warned)
}

test_that("pooled sd(y) flooring a Gaussian trait warns (#2324)", {
  skip_on_cran()
  expect_null(pin_warnings_2323(pin_data_2323()))
  w <- pin_warnings_2323(pin_data_2323(shift = c(0, 10, 100, 1000)))
  expect_length(w, 1L)
  expect_match(w, "t4")
})

test_that("a lognormal response on a large scale warns (#2323)", {
  skip_on_cran()
  expect_null(pin_warnings_2323(
    pin_data_2323(exponentiate = TRUE), lognormal()
  ))
  w <- pin_warnings_2323(
    pin_data_2323(shift = rep(8, 4), exponentiate = TRUE), lognormal()
  )
  expect_length(w, 1L)
  expect_match(w, "rescale")
})

test_that("the pin warning reads each family on its own scale and rows", {
  f <- gllvmTMB:::.warn_sigma_eps_pin_large
  y <- c(1, 2, 3, 100, 101, 102, 5, 5, 5, 999)
  trait_id <- c(0L, 0L, 0L, 1L, 1L, 1L, 2L, 2L, 2L, 0L)
  observed <- c(rep(1L, 9), 0L)
  nm <- c("a", "b", "c")
  ## Unobserved rows and constant traits are ignored.
  expect_no_warning(f(0.05, y, trait_id, rep(0L, 10), observed, nm))
  expect_warning(
    hit <- f(0.2, y, trait_id, rep(0L, 10), observed, nm),
    class = "gllvmTMB_sigma_eps_pin_large"
  )
  expect_identical(hit, c("a", "b"))
  ## Mixed families: the second value belongs to the lognormal rows, whose
  ## spread is that of log(y) (about 0.0099 for trait b).
  fid <- c(0L, 0L, 0L, 3L, 3L, 3L, 0L, 0L, 0L, 0L)
  expect_no_warning(f(c(0.05, 0.0005), y, trait_id, fid, observed, nm))
  expect_warning(
    hit <- f(c(0.05, 0.002), y, trait_id, fid, observed, nm),
    class = "gllvmTMB_sigma_eps_pin_large"
  )
  expect_identical(hit, "b")
})
