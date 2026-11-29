# check-log slice: runaway-warning covr capture (#1745)

**Branch:** `cursor/1128vt-1745-f4b8`  
**Tag:** cursor-cloud-1128  

## Commands

```sh
export R_LIBS_USER=~/R/library NOT_CRAN=true OMP_NUM_THREADS=1
Rscript -e 'testthat::test_file("tests/testthat/test-runaway-warning.R", reporter="summary")'
```

## Change

- `tests/testthat/test-runaway-warning.R`: assert remedy regexps on the runaway warning from the fit with `laplace_warn_thresh = FALSE`, not the first warning from an exiting `tryCatch` on a default-control refit (covr `-O0` stall).

## Not run

- Full `devtools::check()` / 3-OS CI (draft PR).