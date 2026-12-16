# Rank-two Bernoulli quadrature tutorial

## Goal

Show an applied ecologist how to fit matched full and reduced
presence-absence models, check whether quadrature ran, and read
the comparison when the statistic and p-value diagnostics differ.

## Changes and review

`vignettes/articles/aghq-bernoulli.Rmd` uses a generated survey and
shows equivalent long and wide formulas, with annotated model code
and optional expandable blocks. The first two figures show the
observed presence fractions and the five-count comparison of
elapsed time, likelihood-ratio statistics, and the estimated
water effect. A third figure compares the likelihood-ratio
statistics for three nulls across the five node counts. All figures have alt text.
We inspected the plotted values, legends, axes and labels at
article width. Colour and shape both identify the groups.

`_pkgdown.yml` links the article in the menu and index. The scope
remains partial under AGHQ-BIN-02. Rose checked the navigation,
public control names, default and supported regime. The revised
text gives both nine-node fit diagnostics and leaves broader
interval coverage open. It explains the automatically dropped
diagonal for single-observation Bernoulli data and the implicit
logit variance. New examples use the integration-neutral
`loading_ridge` spelling. Issues #2143 and #2144 track terminology
and the historical ridge spelling for future API work. Neither the API nor the implementation
changes in this article branch.

## Checks and publication

See `docs/dev-log/check-log.d/2026-12-14-aghq-tutorial.md`. The executable
article and figure build verify the tutorial in place of a new
package test. This phase covers the local documentation and
review. The article depends on solver PR #2139. Its own PR and
the site deployment follow that integration.
