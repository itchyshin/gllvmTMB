# gllvmTMB 0.9.1 source archive cleanup

Built the release candidate from the staged tree at source commit de1d734e2. R CMD build produced the 5,398,159-byte archive with SHA-256 5ddf65711c35ae2cc61a4d1ab307cb01b47bf787dfde103c218d66df2b5d6313.

Ran R CMD check --as-cran --run-donttest on Fedora 44 with R-devel r91025 and GCC 16.2.1. The check completed with zero errors, zero warnings, two notes, and 24,440 passing assertions. The notes concern the existing unexported TMB call and example timings. Installation emitted no array-bounds warning.

Ran the exact installed package against the #1367 and #1713 tests with NOT_CRAN=true. The synthetic warning checks and the original SAT integration assertions passed. The latent-factor assertions also passed with the existing tolerance. Win-builder accepted the same bytes for R-release and R-devel.

Compared the old and new tarball inventories with tar -tzf. Both copied RDS fixtures and the five previously excluded campaign directories are absent. Lane B remains in the tarball.
