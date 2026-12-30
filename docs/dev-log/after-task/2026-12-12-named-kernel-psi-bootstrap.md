# Named-kernel Psi bootstrap intervals

The bootstrap route uses the exact-zero paired Gaussian sampler and refits
complete responses in the fitted unit and trait order. The output reports
requested, admissible and failed counts. Percentile limits require all
requested draws to pass. The existing profile implementation is outside
this change.

The installed candidate reproduced all 12 percentile pairs from the audited
Paper 1 draw table. The replay retained the 55 zero values for phy/Trait2.
Injecting a missing refit and reversed target names preserved the denominator
of 200, counted two failed draws and withheld the limits. The original draw
table is private and stays with the pilot evidence.

R CMD INSTALL, testthat::test_file for named-kernel-psi-bootstrap,
confint-kernel-derived and named-kernel-psi-profile, and the two-refit smoke
with the Rd-extracted example passed. pkgdown::check_pkgdown() and the
bare-abort check passed. The documentation scan used
`rg -n 'Named-kernel.*bootstrap|bootstrap support|no other method|Explicit' R/z-confint-gllvmTMB.R man/confint.gllvmTMB_multi.Rd`.
The help example changed in those two files. KER-03C remains partial.
This verifies the calculation for the audited draws. Coverage and Paper 2
remain outside the evidence for this change. Full CI and review are pending.
