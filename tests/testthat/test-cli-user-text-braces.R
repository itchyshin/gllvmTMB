## Trait names, levels and column names are user text. cli reads `{` and `}` in
## a message as code, so a trait called `a{b}` used to stop gllvmTMB() and
## extract_Sigma() with "object 'b' not found". Every message below must print
## the name exactly as the user wrote it. `c{` has an unpaired brace, which
## breaks cli markup even when it is doubled.

brace_data <- function(n = 40L, traits = c("a{b}", "c{", "t3")) {
  set.seed(1L)
  z <- rnorm(n)
  d <- expand.grid(
    unit = factor(seq_len(n)),
    trait = factor(traits, levels = traits),
    KEEP.OUT.ATTRS = FALSE
  )
  d$x <- rnorm(nrow(d))
  d$y <- 0.8 * z[as.integer(d$unit)] + rnorm(nrow(d))
  d$value <- as.integer(d$y > 0)
  d
}

error_text <- function(expr) {
  err <- tryCatch(suppressMessages(suppressWarnings(expr)), error = identity)
  expect_s3_class(err, "error")
  ## cli wraps long lines
  gsub("\\s+", " ", cli::ansi_strip(conditionMessage(err)))
}

message_text <- function(x) gsub("\\s+", " ", cli::ansi_strip(paste(x, collapse = " ")))

test_that("a binary fit and extract_Sigma() accept trait names with braces", {
  rlang::reset_message_verbosity(
    gllvmTMB:::.auto_psi_skip_frequency_id(binomial_labs = c("a{b}", "c{", "t3"))
  )
  fit_msgs <- testthat::capture_messages(
    fit <- suppressWarnings(gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = brace_data(),
      trait = "trait",
      unit = "unit",
      family = binomial(),
      control = gllvmTMBcontrol(se = FALSE)
    ))
  )
  expect_match(message_text(fit_msgs), "Affected traits: a{b}, c{, t3.", fixed = TRUE)
  expect_match(
    message_text(fit_msgs),
    "Single-trial binomial traits a{b}, c{, t3 have",
    fixed = TRUE
  )

  msgs <- testthat::capture_messages(
    sigma <- extract_Sigma(fit, level = "unit", link_residual = "auto")
  )
  expect_match(message_text(msgs), "a{b} (binomial): 3.290", fixed = TRUE)
  expect_match(message_text(msgs), "c{ (binomial): 3.290", fixed = TRUE)
  ## The returned note keeps the plain name.
  expect_match(sigma$note, "- a{b} (binomial): 3.290", fixed = TRUE)
  expect_identical(rownames(sigma$Sigma), c("a{b}", "c{", "t3"))
})

test_that("the skipped-Psi message shows braces for every trait kind", {
  show <- function(...) message_text(testthat::capture_messages(
    cli::cli_inform(gllvmTMB:::.auto_psi_skip_message(...))
  ))
  expect_match(show(multinomial_labs = "c{:2"), "contrast traits c{:2,", fixed = TRUE)
  expect_match(show(ordinal_labs = "}o"), "Ordinal traits }o have", fixed = TRUE)
})

test_that("check_auto_residual() names a mixed-family trait with braces", {
  fit <- structure(
    list(
      trait_col = "trait",
      data = data.frame(trait = factor(rep(c("t1", "a{b}", "c{"), each = 2L),
                                       levels = c("t1", "a{b}", "c{"))),
      tmb_data = list(
        family_id_vec = c(0L, 0L, 1L, 2L, 0L, 1L),
        trait_id = c(0L, 0L, 1L, 1L, 2L, 2L)
      )
    ),
    class = "gllvmTMB_multi"
  )
  msg <- error_text(check_auto_residual(fit))
  expect_match(msg, "Trait \"a{b}\" has rows from families", fixed = TRUE)
  expect_match(msg, "Trait \"c{\" has rows from families", fixed = TRUE)
})

test_that("a tree or matrix that misses a level with braces names it", {
  d <- data.frame(`sp{x}` = factor("s{1", levels = c("s{1", "s{2}")),
                  check.names = FALSE)
  call_it <- function(...) error_text(
    gllvmTMB:::.gllvm_abort_uncovered_species_levels(
      levels(d[[1L]]), "other", d, "sp{x}", "{.arg K} rownames", ...
    )
  )
  msg <- call_it()
  expect_match(msg, "`K` rownames do not cover", fixed = TRUE)
  expect_match(msg, "of `sp{x}` has no observations in `data` and is not covered: s{2}.",
               fixed = TRUE)
  expect_match(msg, "of `sp{x}` not covered: s{1.", fixed = TRUE)
  expect_match(call_it(mismatch_tail = "Not in `sp{x}`."), "Not in `sp{x}`.",
               fixed = TRUE)
})

test_that("phylo_coef() names itself when the tree misses a trait", {
  skip_if_not_installed("ape")
  tree <- ape::read.tree(text = "((a:1,b:1):1,c:2);")
  d <- data.frame(trait = factor(c("a", "b", "z{1}")))
  msg <- error_text(gllvmTMB:::.resolve_phylo_coef_precision(
    tree, NULL, d, "trait", rho = 1
  ))
  expect_match(msg, "tip labels for `phylo_coef()` do not cover", fixed = TRUE)
  expect_match(msg, "not covered: z{1}.", fixed = TRUE)
})

test_that("a non-finite predictor names the design column, also via select_lv()", {
  d <- brace_data()
  d[["x{"]] <- replace(d$x, 1L, Inf)
  f <- y ~ 0 + trait + `x{` + latent(0 + trait | unit, d = 1)
  ctl <- gllvmTMBcontrol(se = FALSE)
  expect_match(
    error_text(gllvmTMB(f, data = d, trait = "trait", unit = "unit", control = ctl)),
    "Offending design column: `x{`.",
    fixed = TRUE
  )
  expect_match(
    error_text(select_lv(f, data = d, trait = "trait", unit = "unit",
                         d_max = 1, criterion = "aic", control = ctl)),
    "Offending design column: `x{`.",
    fixed = TRUE
  )
})

test_that("predict() passes on an error text with braces from the formula", {
  d <- brace_data()
  small <- function(v) if (any(v > 100)) stop("value over the {limit") else v
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + small(x) + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  nd <- d[1:3, ]
  nd$x <- 1000
  expect_match(error_text(predict(fit, newdata = nd)), "value over the {limit",
               fixed = TRUE)
})

test_that("errors from R that quote a column name with braces are passed on", {
  d <- data.frame(unit = factor(1:4), s1 = 1:4, s2 = 2:5)
  off <- function(expr) error_text(gllvmTMB:::gll_prepare_offset(
    expr, d, environment(), 2L, 0L, list(poisson()), factor("t1")
  ))
  expect_match(off(quote(`e{1`)), "object 'e{1' not found", fixed = TRUE)
  expect_match(
    error_text(gllvmTMB(traits(s1, `m{1`) ~ 1 + latent(1 | unit, d = 1),
                        data = d, unit = "unit", family = poisson())),
    "m{1",
    fixed = TRUE
  )
})

test_that("the offset message prints a trait name once, without doubled braces", {
  msg <- error_text(gllvmTMB:::gll_prepare_offset(
    quote(eff), data.frame(eff = 2), environment(), 0L, 0L,
    list(gaussian()), factor("a{b}")
  ))
  expect_match(msg, "trait `a{b}` uses `gaussian`", fixed = TRUE)
})

test_that("the slope-only hint prints a covariate with braces", {
  expect_match(
    error_text(gllvmTMB:::parse_re_int_call(quote(0 + `x{` | g))),
    "`animal_slope(x{ | species, A = A)`",
    fixed = TRUE
  )
})

test_that("screen_gllvmTMB() warns about a one-level factor with braces", {
  d <- brace_data()
  d$g <- factor("only{1")
  warns <- testthat::capture_warnings(suppressMessages(try(
    screen_gllvmTMB(value ~ 0 + trait + g + latent(0 + trait | unit, d = 1),
                    data = d, trait = "trait", unit = "unit",
                    family = binomial()),
    silent = TRUE
  )))
  expect_match(message_text(warns), "g = only{1", fixed = TRUE)
})
