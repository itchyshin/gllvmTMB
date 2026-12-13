# gllvmTMB 0.9.1 release cleanup

The release candidate no longer bundles the two upstream-data fixtures. The #1367 test supplies synthetic inputs for the same rank and link combinations. The #1713 test loads the unchanged data from optional psych so its end-to-end numerical checks remain intact. The archive restores the five prior CRAN campaign exclusions.

README.md uses the current package title and directs readers to the installed citation for the version. The pkgdown sidebar links to the current CRAN release. Rose verified the updated rendered sidebar and flagged that the installed citation retains the older title. The change adds no model capability or new public API.

Fedora R-devel passed the built tarball and the focused regressions. See the check-log entry for commands and scope. The platform and CRAN reviews continue on the rebuilt artifact.
