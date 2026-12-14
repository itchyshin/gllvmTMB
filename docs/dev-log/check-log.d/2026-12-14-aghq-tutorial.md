# 2026-12-14 | AGHQ tutorial

The tutorial demonstrates the partial workflow in AGHQ-BIN-02 through
`gllvmTMB()`. The six synthetic fits use complete rank-two Bernoulli
panels without a loading penalty. The four-node long and wide
likelihood-ratio comparisons agree. The nine-node comparison gives
a similar statistic and withholds its p-value on fit diagnostics.

`Rscript --vanilla aghq-guide-example.R` exercised the six fits with the
isolated GitHub build from `4d3d61da7`. The rendered article repeats the
same fits in executable chunks. `pkgdown::build_article("articles/aghq-bernoulli",
lazy = FALSE)` renders the two plots. `pkgdown::check_pkgdown()` checks the
configured site. Pandoc reports deprecation warnings for its math flags.

Scans used `rg -n "binary-priors|^articles:|^navbar:" _pkgdown.yml`
for placement and `rg -ni "AGHQ|adaptive (Gauss|quadrature)"` on the
navigation and existing articles to check the current teaching paths.
The prose passed `slop_check.py`. This documentation phase adds no
estimator and runs no new simulation campaign.
