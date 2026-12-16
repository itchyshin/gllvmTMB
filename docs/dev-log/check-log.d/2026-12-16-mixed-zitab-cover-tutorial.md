# Percentage-cover tutorial with mixed-trait ZITAB

The source article is `vignettes/articles/percentage-cover.Rmd`. The
tutorial table was checked against the independently audited mixed ZITAB
cell summary from the two-stage recovery study on Totoro. The evidence
came from source `8da769e1f02e6e5b51f507c4acf8cee20dff28d3`, with 8,000
datasets and 24,000 fits across mixed ZITAB, mixed TAB, and cover-only ZITAB. Its combined
ledger lives under `~/hsq_work/gllvmTMB-mixed-zitab-20261215/stage2-r1000`.
All four tutorial rows match the recorded counts. The total-only count
was 2,629 of 8,000 mixed ZITAB attempts.

The article ran using a fresh installation of its PR base
(`e03fffcdf`) in an isolated R library. These checks passed.

```sh
R CMD INSTALL --no-multiarch -l /path/to/isolated-library .
Rscript --vanilla -e 'pkgdown::check_pkgdown()'
Rscript --vanilla -e 'pkgdown::build_article("articles/percentage-cover", lazy = FALSE)'
bash tools/check-reader-surface.sh
git diff --check
rg -n 'zi_tab\(|traits\(habitat|condition_on_RE|18\.3%|52\.2%' vignettes/articles/percentage-cover.Rmd
```

The render drew both original plots and ran the new mixed-family fit in
long and wide format. Both new fits passed the optimizer and scaled
gradient checks and agreed in log likelihood within $10^{-4}$. Unconditional
simulation gave 41.1% total zeros. The extra-zero estimate was 20.2% and
the observed total was 39.2%. Pandoc reported its existing `--mathml`
deprecation warning and a MathJax flag warning. The full site build and full local package check
were outside the targeted article check.

Rose's scope check maps the result to `FAM-COVER-ZITAB` at its existing
`partial` status. The article states the scope of the one-factor
simulation and keeps the recovery denominator explicit. The scan
confirmed that long-format calls supply `trait = "trait"`, wide calls use
`traits()`, and both forms use the current `zi_tab()` spelling. No
exported argument, package default, likelihood, or help signature changed.
