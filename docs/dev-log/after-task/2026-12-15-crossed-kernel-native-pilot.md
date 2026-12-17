# Crossed Gaussian kernel likelihood at fixed parameters

## 1. Goal

Verify that the R TMB objective uses each kernel source's own groups at the
archived crossed Gaussian fixed coordinates. This is the coevolution G38c pilot
based on `f56cbb6318c785ec736c13e197fc196a060bb742`.

## 2. Implemented

An optional `kernel_levels_by_tier` vector gives the actual group count for each
source. Its presence selects the column-packed layout of `kernel_group_id`,
with one zero-based group index per stacked response for each source. The
leading precision block supplies the Gaussian prior for each source. With the
optional field absent, the objective uses the existing common group vector.
The exact zero-error paired engine requires that common group layout.

For source `s`, `m_s` is the group count and `g_s(i)` is the group of
measurement `i`. The fixture adds a ridge to the kernel as
`H_s = K_s + 1e-8 I`. Each latent score column and each trait-specific
standardized effect has a normalized `N(0, H_s)` prior. The quadratic form
uses `H_s^(-1)` and the normalization uses `m_s log(2 pi) + log(det(H_s))`.
The fixed marginal covariance between cells `(i,a)` and `(j,b)` is

```text
sum_s H_s[g_s(i), g_s(j)] (Lambda_s Lambda_s' + diag(tau_s^2))[a,b]
  + sigma_eps^2 1{i = j and a = b}
```

At rank zero, `Lambda_s` has zero columns. The model keeps all five
positive entries of `tau_s = exp(log_sd_kernel_diag)` for that source.
TMB integrates the joint Gaussian scores by its Laplace calculation,
which is exact for this likelihood. The observed-cell mask selects responses
before their density contributes.

## 3a. Decisions and Rejected Alternatives

The dense precision arrays keep their existing dimensions and use the group
count to select each active block. Both random vectors use their actual
source-specific lengths. This avoids extra random effects for storage padding.
The Gaussian identity guard matches the approved scope. The test uses the
archived coordinates, including the fixed observation SD of 0.25 and the
kernel ridge of `1e-8`. The pilot retains the original R data-preparation path
by substituting only the crossed fixture's native group and precision fields
after capturing the common-group payload.

## 4. Files Touched

- `src/gllvmTMB.cpp` adds the internal native layout.
- `dev/two-kernel-gaussian/check-crossed-native.R` evaluates the fixed grid.
- `docs/dev-log/after-task/2026-12-15-crossed-kernel-native-pilot.md` records the pilot.

## 5. Checks Run

The isolated worktree's sibling `receipts/` directory holds the build log and
`replay.sh`. Replay pins the current Git revision and SHA-256 hashes of the
source, DLL, driver and input CSVs. Each R driver also checks the compiled DLL
against the copy it actually loaded.

- `MAKEFLAGS=-j1 R CMD INSTALL --no-multiarch --no-docs --no-help --no-demo`
  built the native package and loaded its installed DLL. The worktree replay
  caps each local R check at one BLAS and one OpenMP thread. The final build
  took 84.58 seconds.
- `Rscript --vanilla dev/two-kernel-gaussian/check-crossed-native.R` checked the
  crossed archive at ranks (0,0), (0,1), (1,0) and (1,1), with complete and
  measured observations and five held-left-group splits in each case.
  All 48 likelihoods matched to 1.99e-13 versus the Python dense reference
  and 3.41e-13 versus Julia. The held conditional log scores matched the
  Python reference to 2.13e-13. The run took 13.66 seconds.
- The archived `probe_rank_zero_fixed.R` exercises all 40 common-group cases.
  The largest gaps were 2.42e-13 versus the dense reference and
  2.70e-13 versus Julia.
- Three exact zero-error common-group cases from
  `test-paired-exact-marginal-gaussian.R` passed 19 expectations. These
  compare native objectives and gradients with the independent dense oracle.
  The single named-kernel probe captured a TMB payload identical to the same
  unnamed kernel's payload and returned a finite likelihood and gradient.

## 6. Tests of the Tests

Rotating the right group indices changes the rank-zero likelihood by about
0.46565. The driver checks that a group index valid against the array capacity
can still fail against the smaller source. It also exercises a truncated map,
invalid and fractional group counts, a shortened random-effect vector,
non-Gaussian metadata and an attempt to use the exact paired marginal with
crossed groups. The public formula still rejects different grouping variables.

## 7a. Issue Ledger

G38c implements the isolated native fixed-point pilot. The work is on a local
branch. PR #2140 is the existing rank-preview lane. The preceding source
inventory found that PRs #1854, #1838 and #2062 target other changes. The
pilot defines its own source-specific internal data field. Roadmap status is
N/A.

## 8. Consistency Audit

`rg -n 'kernel_group_id|kernel_levels_by_tier' R/fit-multi.R src/gllvmTMB.cpp`
shows the original R producer and the two native consumers for source
metadata and the linear predictor. Both the latent and diagonal score
density use the same actual group count and corresponding precision block.
The zero-error paired branch keeps its common-group payload and was checked
with its existing fixture. No package examples, roxygen, generated Rd files,
vignettes or pkgdown surfaces are edited by this pilot. The coordinates and
review receipts stay in the source worktree and its sibling directory.

## 9. What Did Not Go Smoothly

The probe first compared the fixed design on masked rows as well as measured
rows. The fitter uses the latter for the likelihood. The check now compares
the complete mask and separately checks the response and design values on its
observed cells. TMB also serializes integer counts as doubles before the
native tape is built. The native guard accepts either storage type and
requires a finite, whole group count within the precision array capacity.

## 10. Known Residuals

The next gate is independent mathematical review of this source and the
fixed-point receipts. Fitted recovery and selection on crossed groups need
their own evidence. The common-group exact route at zero observation SD is
separate from this positive-observation-SD pilot. Full package checks and
cross-platform builds were outside this fixed-input slice.

## 11. Team Learning

Retain the source counts beside the packed row maps. Deriving the count from
the largest observed index can silently change a fold when a group is absent.
The probe compares a held-left training fold with and without that unobserved
group retained in its precision. The corresponding training marginal agrees
because the omitted Gaussian scores integrate to one conditional on the
remaining scores.

Memory receipt: applied the source-pinning, separate ownership and
fixed-coordinate evidence rules from the project and hub contracts.

Golden Set: the archived crossed dense Python and Julia CSVs and the existing
common-group likelihood oracles are the comparators for this pilot.

## 12. Cross-Product Coverage

Covers native R TMB fixed Gaussian identity-link likelihoods with two
crossed dense kernels and fixed positive observation SD, zero or one latent
column per source, five trait SDs per source, complete and masked responses,
and held-left training sets with all right groups represented. Existing
common-group Gaussian and single named-kernel likelihood inputs were checked.

Does NOT cover public formula assembly, optimizing crossed models, BIC or
selector admission, non-Gaussian families, zero-observation-error crossed
kernels, inference, recovery or released support.
