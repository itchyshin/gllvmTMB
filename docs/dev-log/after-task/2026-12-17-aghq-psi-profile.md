# Describe unique variance near zero in a Poisson AGHQ fit

Added `aghq_psi_profile()` with a variance grid and per-refit status.
The help shows both long and wide syntax, and the pkgdown reference
index lists the diagnostic. The validation register keeps the
experimental point estimator and diagnostic at partial.

The [receipt](../check-log.d/2026-12-17-aghq-psi-profile.md) records
the direct integration check. The diagnostic has no effect on the
package fitting defaults or formula grammar. Its evidence concerns
likelihood shape, so interval coverage does not apply to this slice.
The branch is prepared for maintainer review before merge.
