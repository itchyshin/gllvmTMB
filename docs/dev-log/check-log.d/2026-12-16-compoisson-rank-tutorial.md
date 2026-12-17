# Check log for the private COM-Poisson rank tutorial

## Goal

Verify the literal R tutorial code, packaged fixture, and local HTML on
`codex/compoisson-rank-starts`, based on `d9865717551c138c3c19f9693a81b0c4cc6c818b`.
The paired public draft #2140 is a separate scope.

## Commands

Run from the R worktree. `replay.R` and `check-page.py` are the retained
local verification drivers in `run`. `article-code.R` is extracted from
the two visible article chunks.

```sh
fixture='/Users/z3437171/Dropbox/Github Local/coevolution/scripts/rank-selection/fixture/compoisson-clades'
private_base='/Users/z3437171/Dropbox/Github Local/coevolution/.unlazy/rank-selection/compoisson-package-r/training-start-messages'
run="$PWD/.unlazy/compoisson-rank-r-tutorial"
cmp "$fixture/responses.csv" inst/extdata/structured-rank-compoisson-responses.csv
cmp "$fixture/kernel-left.csv" inst/extdata/structured-rank-compoisson-kernel.csv
shasum -a 256 inst/extdata/structured-rank-compoisson-*.csv
git diff --exit-code ad5701e828dcc3596f5e22078f59513bb3e77ca4..HEAD -- R src NAMESPACE
awk '/^```\{r named-compoisson-rank-(selection|results), eval=FALSE\}/{chunk=1; matched++; next} chunk && /^```$/{chunk=0; print ""; next} chunk{print} END {exit !(matched == 2 && !chunk)}' vignettes/articles/model-selection-latent-rank.Rmd > "$run/article-code.R"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 timeout 480s Rscript --vanilla "$run/replay.R" "$run/lib" "$run/article-code.R" "$private_base/shortcut-grid" > "$run/replay.log" 2>&1
export RANK_R_ARTICLE="$PWD/vignettes/articles/model-selection-latent-rank.Rmd"
export RANK_R_RENDER="$run"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 timeout 360s Rscript --vanilla -e '.libPaths(c(file.path(Sys.getenv("RANK_R_RENDER"), "lib"), .libPaths())); cat("Render library:", find.package("gllvmTMB"), "\n"); print(system.time(rmarkdown::render(Sys.getenv("RANK_R_ARTICLE"), output_file = "model-selection-latent-rank.html", output_dir = Sys.getenv("RANK_R_RENDER"), intermediates_dir = Sys.getenv("RANK_R_RENDER"), knit_root_dir = Sys.getenv("RANK_R_RENDER"), clean = TRUE)))' > "$run/render.log" 2>&1
/Users/z3437171/miniconda3/bin/python "$run/check-page.py"
rg -n 'COM-Poisson ranks|structured-rank-compoisson|approximate likelihood|Information criteria for this workflow' vignettes/articles/model-selection-latent-rank.Rmd
rg -n '\bS_B\b|\bS_W\b|\\bf S' -- vignettes/articles/model-selection-latent-rank.Rmd man/COMPoisson.Rd
git diff --check
```

## Results

- The two package assets matched their paired fixtures byte for byte.
  SHA-256 for responses is `4432ed05763ee55d8960ee7c2ad8ff3f622980c13a6e4fa4107e50c3ff1aae18`
  and for the kernel is `fa03a0e19b3bd819132c6c866b580ac94b7ec6137aea279f946c1a0d5da6372d`.
- The local package copy added the two CSVs under `extdata`. The loaded
  DLL matched the archived compiled binary by SHA-256
  `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.
  The runtime paths `R`, `src`, and `NAMESPACE` matched archived source
  `ad5701e828dcc3596f5e22078f59513bb3e77ca4`.
- The literal replay passed in 237.139 seconds on R 4.6.0. The four
  losses agreed with the saved grid within `1e-7`, all 16 folds were
  eligible, both selected ranks were zero, and the refit used 1,144
  counts. The BIC call was refused before fitting. The extracted code
  SHA-256 is `f15171a772f3ebba59c39b5f1c5132bdc29a220d43456cd32a49581ca6dae702`.
- `rmarkdown::render()` rendered the full article in 86.242 seconds.
  Pandoc reported the pre-existing `--mathjax` deprecation. The HTML
  SHA-256 is `9fb3d3adbe63920b19616667ded0fe6acf852479064505e4277c895f7a2a142b`.
  Both Chrome viewport checks passed at 1280 × 880 and 390 × 844. The
  section anchor, two visible code blocks, four-row table, and captions
  for the two existing Gaussian figures were present. The code wrapper
  responded to arrow-key horizontal scrolling in the narrow viewport.
- The wording scan located the approximate score and IC boundary in the
  new section. The legacy notation scan had no matches. The after-task
  report passed the structure check. The repo-wide acceptance scan still
  finds unrelated open iSDM response-information and temporal AR(1)
  ledgers, identical in scope to the public preview's report.

## Claim boundary

These checks are for one local tutorial, its packaged data, and the
private COM-Poisson blocked-CV path. Package-wide CI, public deployment,
rank-selection calibration, and information-criterion validation are
outside this result.
