# GitHub release candidate 0.9.0

Base: `22fad21f0dc0aea4c41046d4abd9674ee07ecb3f`, current origin/main.
Candidate release version: 0.9.0, prepared for GitHub release only.

`DESCRIPTION` and `NEWS.md` now identify 0.9.0. The new notes are the
entries added or changed since v0.8.0; the v0.8.0 section is preserved. The
unresolved `#TBD` reference was removed rather than guessed. The candidate
changes no R or C++ production source. Three exact-zero checks in an existing
prediction regression now use a strict `1e-14` bound after the initial full
candidate check found six round-off differences no larger than `5.6e-17`.

Checks: `git diff --check`, version/heading consistency, and placeholder scan
PASS. Candidate pkgdown PASS. The focused prediction regression passes 39/39
in 10.7 seconds. The first full candidate R CMD check reported six failures
in this test; the updated test is in a rebuilt full check now running. The
The rebuilt full candidate R CMD check exited 0 with 1 NOTE, the existing
unexported `TMB:::EvalADFunObject` import note. Check log SHA-256:
`4fc969900631a4ab321217b14b85102d374999892644fc69ad97bc1708da693e`.
Built source tarball SHA-256: `c6a0e3fd577d57da30c564377a3582e7839a8587a43f6e7aaa8e55ac9d2a5959`.
Three-OS Actions checks and Rose audit remain pending. No CRAN submission is
planned.
