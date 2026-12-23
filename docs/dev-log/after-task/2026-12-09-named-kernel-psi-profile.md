# Named-kernel Psi profile limits

The public route selects one direct Psi variance by kernel and trait name
on the exact paired Gaussian route. It constrains that variance and fits the
remaining parameters with the original objective and gradient. Bounds require
a checked likelihood-ratio crossing or an evaluated zero within the cutoff.
The output records missing limits with separate optimizer and search statuses.

The four audited n=200 profiles guided the search and projected-gradient
checks. All four reached zero on the lower side. The tests use an analytic
quadratic with coupled nuisance parameters to check the crossing, tier-major
ordering and zero boundary. They also exercise optimizer failure and an
exhausted search. KER-03C remains partial. The cutoff uses a one-degree-of-
freedom chi-square reference. Coverage at the boundary remains unmeasured.

R CMD INSTALL and testthat::test_file passed for named-kernel-psi-profile,
confint-kernel-derived and profile-bounds-terminus. The help example passed
after extraction with tools::Rd2ex. pkgdown::check_pkgdown() passed.
The bare-abort count remains within its threshold. The wording scan used
`rg -n 'named.kernel profile|no other method|only wald|wald only' R/z-confint-gllvmTMB.R man/confint.gllvmTMB_multi.Rd`.
The changed example appears in those two files. This change adds no
likelihood or formula syntax. Full CI and independent review are pending.
