# After Task: GitHub release candidate 0.9.0

## Goal

Prepare a versioned GitHub release candidate for the changes merged since v0.8.0.

## Implemented

DESCRIPTION now declares 0.9.0. NEWS.md has a new 0.9.0 section with the additions and changed entries since v0.8.0, followed by the unchanged v0.8.0 notes. The unresolved #TBD reference was removed without inventing an issue number.

## Files Changed

- DESCRIPTION: version 0.9.0.
- NEWS.md: release notes and preserved v0.8.0 section.
- docs/dev-log/check-log.d/2026-12-01-github-release-0.9.0.md.
- This report.
- tests/testthat/test-phylo_rr-predict-newdata-1138.R: three exact-zero
  expectations changed to a strict `1e-14` bound after six round-off failures
  (maximum difference `5.6e-17`) in the first full candidate check.

## Checks Run

- git diff --check: PASS.
- Version and release-heading consistency: PASS.
- Placeholder scan: PASS.
- Candidate pkgdown: PASS on the release worktree.
- Focused prediction regression: PASS, 39/39 in 10.7 seconds.
- First candidate R CMD check: FAIL, six exact-zero assertions in the
  prediction regression above. After the focused 39/39 pass, the rebuilt
  standard check including vignettes exited 0 with 1 NOTE about the existing
  `TMB:::EvalADFunObject` import. Check log SHA-256:
  `4fc969900631a4ab321217b14b85102d374999892644fc69ad97bc1708da693e`;
  built tarball SHA-256:
  `c6a0e3fd577d57da30c564377a3582e7839a8587a43f6e7aaa8e55ac9d2a5959`.
- Three-OS Actions checks: pending.
- Rose pre-publish review: PASS for opening the release-prep PR; tag approval
  remains pending until CI and the NOTE disposition are complete.

## Consistency Audit

The candidate version matches the new NEWS heading. The prior v0.8.0 notes
remain present. The new notes contain no #TBD reference. The candidate
pkgdown check and rebuilt full package check passed; the NOTE is the existing
TMB namespace import notice.

## Tests of the Tests

No test was added. Three exact-zero assertions now allow a strict `1e-14`
numerical difference after the first full check showed differences no larger
than `5.6e-17`. The focused file passes 39/39. The rebuilt standard package
check passes with one NOTE about the existing TMB namespace import.

## What Did Not Go Smoothly

NEWS had accumulated new entries under the old v0.8.0 heading. Comparing it with the tagged file let me move only new or modified entries into 0.9.0 while restoring the exact old section.

## Team Learning

Compare release notes against the last tag before changing headings; this avoids carrying new entries under an old version.

## Design and Documentation Updates

The package version and NEWS are updated. No design, API reference, or article source changed.

## pkgdown Updates

No site source or navigation changed. Candidate pkgdown passed on this
release worktree.

## GitHub Issue Maintenance

No issue was opened, closed, or edited. The unknown issue reference was removed from NEWS.

## Remaining Risks and Known Limitations

Exact-head CI is pending. The remaining NOTE concerns the existing unexported
`TMB:::EvalADFunObject` import and needs final release disposition. No tag or
GitHub Release exists yet. No CRAN submission is planned. The deferred MSPL
multiplier is excluded from this candidate.

## Next Command

Complete the three-OS Actions checks, then obtain final release signoff.

## Rose Verdict

PASS for opening a release-prep PR for 3-OS CI. Tagging remains blocked on
3-OS CI, disposition of the existing NOTE, and final release signoff.
