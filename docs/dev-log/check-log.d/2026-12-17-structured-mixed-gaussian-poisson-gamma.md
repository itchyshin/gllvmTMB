# Check log for Gaussian–Poisson–Gamma rank selection

## Goal

Check the public named-rank selector and fitting shortcut for
partially observed Gaussian identity, Poisson log and Gamma log traits
under two group covariance sources.

## Source

The R candidate starts at `eb50de80b`. The local tests load
R source from this checkout with `pkgload`. The native library comes
from the earlier `compoisson-rank-base-lookups` build. Every tracked
`src/` file matched its build source byte for byte. The copied library
SHA-256 is `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.

## Commands and results

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(".", compile = FALSE, reset = TRUE, quiet = TRUE); testthat::test_dir("tests/testthat", filter = "select-lv-mixed-(gaussian-poisson-gamma|gaussian-gamma|poisson-gamma|poisson-nb2)$", stop_on_failure = TRUE, reporter = "summary")'
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(".", compile = FALSE, reset = TRUE, quiet = TRUE); testthat::test_dir("tests/testthat", filter = "select-lv-mixed-(gaussian-poisson-gamma|gaussian-gamma|poisson-gamma|poisson-nb2|bernoulli|subsets)$", stop_on_failure = TRUE, reporter = "summary")'
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 Rscript --vanilla .unlazy/gpg-r/check-reader.R "$receipt"
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 Rscript --vanilla -e 'invisible(tools::parse_Rd("man/select_lv.Rd")); pkgdown::check_pkgdown(".")'
rg -n 'requires Gamma log paired with either|Pair Gamma' R man vignettes tests/testthat
git diff --check

# Focused replay using the attached volume for R's temporary files
r_tmp=$(mktemp -d '/Volumes/My Passport/codex-gpg-r-tmp.XXXXXX')
r_link=$(mktemp -d /private/tmp/codex-gpg-r-link.XXXXXX)
ln -s "$r_tmp" "$r_link/temp"
trap 'unlink "$r_link/temp"; rmdir "$r_link" "$r_tmp"' EXIT
TMPDIR="$r_link/temp" OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(".", compile = FALSE, reset = TRUE, quiet = TRUE); testthat::test_file("tests/testthat/test-select-lv-mixed-gaussian-poisson-gamma.R", stop_on_failure = TRUE, stop_on_warning = TRUE, reporter = "summary")'
shasum -a 256 "$receipt/public-r-ic.csv" "$receipt/public-r-cv.csv" "$receipt/public-r-cells.csv" > .unlazy/gpg-r/reader-before.sha256
TMPDIR="$r_link/temp" OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 Rscript --vanilla .unlazy/gpg-r/check-reader.R "$receipt"
shasum -a 256 --check .unlazy/gpg-r/reader-before.sha256
```

The first suite passed 43 expectations across four files. After adding
the discrete held-score guard, the expanded suite passed 98 expectations
across six files. The host emitted 19 temporary-directory creation
warnings due to low disk space. No fit or test expectation failed. The
focused replay with R's temporary files on the attached volume passed
all 37 expectations without warnings. The temporary symlink supplies
a path without spaces, as required by this R runtime.

The reader command ran the literal new tutorial example and reported four
information-criterion rows and sixteen finite blocked scores. Cell BIC,
group BIC and blocked CV selected `(phy = 1, tip = 1)`. Thirty-two fold
audits across the explicit call and shortcut matched fitted row and
trait keys with measured training cells and confirmed the held
partition used in scoring. The shortcut reproduced candidate and fold
tables, selected ranks, coefficients and log likelihood. The replay
after the held-score change passed with the same SHA-256 for each of
the three reader receipts. The help page parsed and the pkgdown check reported no problems. The stale
wording search found only the updated Roxygen and help wording.

The reader receipt directory is
`coevolution/.unlazy/rank-selection/family-coverage/`. It contains
`public-r-ic.csv`, `public-r-cv.csv` and `public-r-cells.csv`.
`$receipt` in the command refers to that directory.

## Scope

These checks cover the named two-source rank grid on this
fixture, including missing cells and a required training fold with no
positive Poisson counts. Full package and hosted checks were outside
this local verification. See the linked after-task report for the
tutorial checks.
