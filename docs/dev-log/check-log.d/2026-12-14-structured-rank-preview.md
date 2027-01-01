# Structured rank preview review checks

Verify the public eligibility wording and the all-zero Poisson trait
refusal on the draft based on `be3e29176`. See validation register
MS-03 and the [after-task report](../after-task/2026-12-14-structured-rank-preview.md).

## Commands

Ran from the package root on the preview worktree.

```sh
git diff --exit-code be3e29176 -- src DESCRIPTION
test -z "$(git ls-files --others --exclude-standard -- src DESCRIPTION)"
scratch="$HOME/.codex/worktrees/structured-rank-preview"
baseline_dll="$HOME/.codex/worktrees/rank-selection-baseline-r/library/gllvmTMB/libs/gllvmTMB.so"
mkdir -p "$scratch/r-audit-library"
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 R CMD INSTALL --no-libs --no-test-load --library="$scratch/r-audit-library" .
mkdir -p "$scratch/r-audit-library/gllvmTMB/libs"
cp "$baseline_dll" "$scratch/r-audit-library/gllvmTMB/libs/gllvmTMB.so"
cmp "$baseline_dll" "$scratch/r-audit-library/gllvmTMB/libs/gllvmTMB.so"
export R_LIBS="$scratch/r-audit-library" OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
NOT_CRAN=true Rscript --vanilla - <<'RS'
library(gllvmTMB)
library(testthat)
context <- new.env(parent = asNamespace("gllvmTMB"))
context$skip_if_not_heavy <- function() {
  if (!identical(Sys.getenv("GLLVMTMB_HEAVY_TESTS"), "1")) skip("bounded legacy run")
}
Sys.setenv(GLLVMTMB_HEAVY_TESTS = "1")
files <- c("test-select-lv-public-structured.R", "test-select-lv-structured.R",
           "test-select-lv-anova.R", "test-select-lv-refusal-classes.R", "test-select-lv-weights.R")
counts <- c("passed", "failed", "warning", "skipped", "error")
totals <- setNames(rep(0L, length(counts)), counts)
for (file in files) {
  if (file == "test-select-lv-anova.R") Sys.unsetenv("GLLVMTMB_HEAVY_TESTS")
  res <- as.data.frame(test_file(file.path("tests/testthat", file), env = context,
                                reporter = "summary", stop_on_failure = TRUE))
  print(colSums(res[counts]))
  totals <- totals + colSums(res[counts])
}
print(totals)
stopifnot(all(totals[c("failed", "warning", "error")] == 0L))
RS
Rscript --vanilla - <<'RS'
preview <- file.path(path.expand("~"), ".codex", "worktrees",
                     "structured-rank-preview", "tutorial-audit")
dir.create(preview, recursive = TRUE, showWarnings = FALSE)
env <- new.env()
path <- rmarkdown::render("vignettes/articles/model-selection-latent-rank.Rmd", output_dir = preview,
                          envir = env, quiet = TRUE)
stopifnot(file.exists(path), nrow(env$eligible) == 4L,
          is.null(env$short$selected_ranks), nrow(env$short$table) == 4L,
          all(env$short$table$status != "ok"), nrow(env$grid$table) == 6L,
          all(env$grid$table$status == "ok"),
          identical(unname(unlist(env$grid$selected_ranks)), c(1L, 1L)))
cat(path, "\n", "Gaussian eligible:", nrow(env$eligible),
    " Grouped binomial eligible:", nrow(env$grid$table),
    " Deliberately incomplete Gaussian rows:", nrow(env$short$table), "\n")
RS
Rscript --vanilla -e 'pkgdown::check_pkgdown()'
```

## Results and scope

The native library matched the pinned build. The focused tests passed
195 assertions with zero failures or warnings and three heavy legacy
checks skipped. The article had four eligible Gaussian rows, six
eligible grouped-binomial rows, and four deliberately failed Gaussian
rows with no selected ranks. The grouped-binomial example selected rank
one for each source. pkgdown found no problems. Pandoc reported
deprecated math-rendering switches.

The test additions cover the Poisson pre-fit refusal. The article and
focused tests exercise only their documented families and fixtures.
Full package CI, structured rank recovery and post-selection coverage
remain open.
