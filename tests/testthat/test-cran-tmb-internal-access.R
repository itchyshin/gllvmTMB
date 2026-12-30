## CRAN pretest NOTE: "Unexported object imported by a ':::' call:
## 'TMB:::EvalADFunObject'". The joint exact score in the developer-only
## optimizer diagnostics (gllvmTMB_multi_fit) and one qualification test
## called TMB:::EvalADFunObject(obj$env$ADGrad, theta, order = 0). Both now
## use obj$env$f(theta, order = 0, type = "ADGrad"), MakeADFun's internal
## evaluator reached through the returned object. With type = "ADGrad" it
## makes the same EvalADFunObject(ADGrad, theta, order = 0) call.
##
## 1. No parsed `TMB:::` in package R code or tests. Comments and string
##    literals do not count, matching tools:::.check_packages_used().
## 2. The replacement returns exactly the same joint score as the
##    unexported TMB function, reached with getFromNamespace() (not a
##    ':::' call).

tmb_internal_access_files <- function() {
  dirs <- c(gllvmTMB_pkg_file("R"), gllvmTMB_pkg_file("tests"))
  dirs <- dirs[dir.exists(dirs)]
  unlist(lapply(dirs, list.files, pattern = "\\.[Rr]$", recursive = TRUE,
    full.names = TRUE), use.names = FALSE)
}

## Returns "file:line" for every parsed `TMB:::` token.
tmb_internal_access_hits <- function(files) {
  hits <- character()
  for (file in files) {
    pd <- utils::getParseData(parse(file, keep.source = TRUE))
    if (is.null(pd)) next
    ns <- which(pd$token == "NS_GET_INT")
    for (i in ns) {
      ## The package symbol sits in the same parent expression, just before
      ## the `:::` token.
      sib <- which(pd$parent == pd$parent[i] & pd$token == "SYMBOL_PACKAGE" &
        seq_len(nrow(pd)) < i)
      if (length(sib) >= 1L && identical(pd$text[sib[length(sib)]], "TMB")) {
        hits <- c(hits, sprintf("%s:%d", basename(file), pd$line1[i]))
      }
    }
  }
  hits
}

test_that("package R code and tests contain no parsed TMB::: call", {
  files <- tmb_internal_access_files()
  expect_gt(length(files), 0L)
  expect_true(any(basename(files) == "fit-multi.R"))
  expect_identical(tmb_internal_access_hits(files), character())
})

test_that("the TMB::: scanner sees code but ignores comments and strings", {
  tmp <- tempfile(fileext = ".R")
  writeLines(c(
    "# TMB:::comment",
    "s <- \"TMB:::string\"",
    "a <- gllvmTMB:::internal()",
    "b <- TMB::MakeADFun"
  ), tmp)
  expect_identical(tmb_internal_access_hits(tmp), character())
  writeLines("c <- TMB:::EvalADFunObject(x)", tmp)
  expect_identical(tmb_internal_access_hits(tmp), paste0(basename(tmp), ":1"))
})

test_that("obj$env$f(type = 'ADGrad') equals TMB's unexported EvalADFunObject", {
  skip_if_not_installed("TMB")
  set.seed(1207)
  n <- 40L
  p <- 3L
  d <- expand.grid(site = seq_len(n), trait = paste0("t", seq_len(p)))
  z <- rnorm(n)
  lam <- c(0.8, 0.5, 0.3)
  d$y <- 0.2 * match(d$trait, paste0("t", seq_len(p))) +
    lam[match(d$trait, paste0("t", seq_len(p)))] * z[d$site] +
    rnorm(nrow(d), sd = 0.5)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = d, trait = "trait", unit = "site"
  )))
  obj <- fit$tmb_obj
  expect_true(exists("f", envir = obj$env, inherits = FALSE))
  full <- obj$env$last.par
  eval_unexported <- utils::getFromNamespace("EvalADFunObject", "TMB")
  old <- eval_unexported(obj$env$ADGrad, full, order = 0L)
  new <- obj$env$f(full, order = 0, type = "ADGrad")
  expect_true(is.numeric(new))
  expect_identical(length(new), length(full))
  expect_true(all(is.finite(new)))
  expect_identical(new, old)
  ## The evaluator does not move the stored parameter state.
  expect_identical(obj$env$last.par, full)
  ## At the conditional mode the random-effect block of the joint score is
  ## (numerically) zero.
  expect_lt(max(abs(new[obj$env$random])), 1e-6)
})
