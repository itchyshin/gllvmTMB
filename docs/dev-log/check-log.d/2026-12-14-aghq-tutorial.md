# 2026-12-14 | AGHQ tutorial

The tutorial demonstrates the partial workflow in AGHQ-BIN-02 through
`gllvmTMB()`. The synthetic data are complete rank-two Bernoulli panels.
The four-node long and wide likelihood-ratio comparisons agree. The
five-count sweep compares elapsed time, the focal response coefficient,
the likelihood-ratio statistic, and diagnostic status on the same data.
The 4, 5, 7, 9 and 13 node comparisons complete. The figures and the table
describe the fitted example, and the timings
describe the machine that built the article.

`Rscript --vanilla check-unique.R` in the private verification directory
checked the exact build from `4d3d61da7`. The explicit `unique = FALSE`,
explicit `TRUE`, and omitted `unique` cases use AGHQ and have equal log
likelihoods on the example. Comparing `extract_Sigma()` with
`link_residual = "auto"` and `"none"` added π²/3 to each diagonal.
The resolved control scale was 2 for `loading_ridge = 2`,
`aghq_ridge = 2`, and a loading row specifying `ridge(0.25)`.

`pkgdown::build_article("articles/aghq-bernoulli", lazy = FALSE)` executed
the renamed long-data example, the wide example, and all five node
counts in the same build. `pkgdown::check_pkgdown()` passed. Pandoc
reported deprecation warnings for its math flags.

Scans used `rg -n "binary-priors|^articles:|^navbar:" _pkgdown.yml`
for placement and `rg -ni "AGHQ|adaptive (Gauss|quadrature)"` on the
navigation and existing articles to check the current teaching paths.
The prose passed `slop_check.py`. This documentation phase adds no
estimator and runs no new simulation campaign.

The expanded article uses annotated model code and collapsible
simulation and sweep code. All 15 matched comparisons of three
null models at five node counts completed. At four nodes the
likelihood-ratio statistics were 0.1600, 2.0536 and 15.3983 for
one, two and six fixed slopes. The rendered table records both
log likelihoods, degrees of freedom and p-value availability.
