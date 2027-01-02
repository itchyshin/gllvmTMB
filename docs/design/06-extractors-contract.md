# Extractors Contract

## Temporal source provider

`extract_temporal(fit)` returns public `series`--`time` labels, the selected
mode and structure, either `phi` or the OU rate, temporal loadings where
present, `temporal_indep_variance` for `indep`, and
`temporal_Psi_variance` for `latent(unique = TRUE)`.
It does not relabel ordinary unit/unit-observation components as temporal
states. For an unreplicated Gaussian `temporal_indep()` source by itself,
`forecast_temporal()`, `profile_temporal()`, `bootstrap_temporal()`, and
`compare_temporal()` have separate bounded contracts. The forecast conditions
on fitted parameter values for future occasions of existing series; its
`se.fit` is not a calibrated prediction interval. Generic new-data prediction,
generic intervals and profiles, automatic selection, source-pair versions, and
other temporal modes remain explicit unsupported routes.

**Maintained by:** Emmy (R package architecture / S3 surface)
and Fisher (statistical inference semantics).
**Reviewers:** Curie (test fixtures cross-check), Boole
(extractor-vs-keyword consistency), Rose (validation-debt
audit), Pat (applied user-facing return-value clarity).

Every `extract_*()` function on the `gllvmTMB_multi` class is
a public contract: it must return a well-typed object whose
shape, dimensions, and meaning are stable, documented, and
tested. This doc records the contract for each extractor, its
current coverage state, and the boundary statements
distinguishing what an extractor returns from what it does NOT
return.

## Status discipline

4-state vocabulary (`covered / claimed / reserved / planned`).
Each row in the coverage matrix below labels its (extractor x
regime) cell with one of these states. **Vocabulary
clarification**: this doc uses the parser-syntax 4-state
vocabulary, *not* the validation-debt-register 4-state
vocabulary (`covered / partial / opt-in / blocked`). The
validation-debt register
(`docs/design/35-validation-debt-register.md`, Phase 0A step 7)
will translate between them.

**The promotion rule**: an extractor cell moves from
`claimed` to `covered` only when a `tests/testthat/test-*.R`
file exercises that extractor on a fit of that regime AND the
test makes a concrete assertion about the return value
(shape + numerical value within a documented tolerance).

## Coverage matrix (Phase 0A 2026-05-16 snapshot)

For each extractor, the columns are:

- **G** = Gaussian single-family (the M0 baseline).
- **B** = binomial single-family (the M2 milestone).
- **N** = non-Gaussian single-family
  (Poisson / NB2 / Gamma / Beta / etc., post-CRAN families).
- **M** = mixed-family (`family = list(...)`), the
  unparalleled-capability differentiator per vision item 5
  (non-delta families only; delta families deferred — see
  `docs/design/02-family-registry.md`).

Status legend: `c` covered, `cl` claimed (Phase 0B
verification pending), `r` reserved (planned for M1/M2),
`p` planned (post-CRAN).

| Extractor | G | B | N | M | Notes |
|-----------|---|---|---|---|-------|
| `extract_Sigma(fit, level, part)` | c | cl | cl | cl | per-level $\Sigma = \Lambda\Lambda^\top + \Psi$; `level = "phy"/"spatial"` are variance-share shortcuts, not peer levels |
| `extract_Sigma_table(fit, level, part, measure)` | c | cl | cl | c | report-ready point-estimate table view over `extract_Sigma()`; intervals intentionally absent |
| `extract_Sigma_B(fit)` | c | cl | cl | cl | legacy alias for `level = "B"` ($\equiv$ `"unit"`) |
| `extract_Sigma_W(fit)` | c | cl | cl | cl | legacy alias for `level = "W"` ($\equiv$ `"unit_obs"`) |
| `extract_Omega(fit)` | c | cl | cl | cl | cross-partition integration (phy/spatial shares back into unit-tier) |
| `extract_correlations(fit, method, link_residual)` | c | cl | cl | cl | point, Fisher-z, Wald, bootstrap; accepted profile token stops with typed withdrawal |
| `extract_cross_correlations(fit, level, contrasts, method)` | c | cl | cl | cl | one `multinomial()` trait with ordinary shared `latent()` tier; point, Wald, bootstrap; profile token stops with typed withdrawal |
| `extract_communality(fit)` | c | cl | cl | cl | $H^2 + C^2 + \psi^2 = 1$ partition |
| `extract_repeatability(fit)` | c | cl | cl | cl | ICC / R |
| `extract_phylo_signal(fit)` | c | cl | cl | cl | phylogenetic $H^2$ |
| `extract_residual_split(fit)` | c | cl | cl | cl | OLRE $\sigma^2_d / \sigma^2_e / \sigma^2_{\text{total}}$ |
| `extract_ordination(fit, level)` | c | cl | cl | cl | factor scores (rotation-invariant up to orthogonal transform) |
| `extract_latent_scores(x, level)` | c | cl | cl | cl | latent random-effect scores (`n × K` matrix); fitted modes or simulation truth |
| `extract_fourthcorner(fit, environment, traits, level)` | c | cl | c | cl | Numeric interactions on the link scale. Tests cover Gaussian point estimates and Poisson estimates and Wald calculations. |
| `extract_proportions(fit)` | r | r | r | r | delta-family conditional probability — reserved (post-CRAN; depends on delta-family support) |
| `extract_cutpoints(fit)` | r | r | cl | r | ordinal-probit thresholds, including mixed-family fits with ordinal traits |
| `extract_ICC_site(fit)` | c | cl | cl | cl | legacy ICC; superseded by `extract_repeatability()` |
| `bootstrap_Sigma(fit, n_boot, level, what, link_residual)` | c | cl | cl | cl | parametric-bootstrap path |
| `getLoadings(fit, level, rotate)` | c | cl | cl | cl | raw or rotated $\Lambda$ matrix |
| `rotate_loadings(fit, level, method)` | c | cl | cl | cl | none / varimax / promax post-fit rotation |
| `extract_rotated_loadings_table(fit, level, method, loading_scale)` | c | cl | cl | cl | report-ready tidy rows over `rotate_loadings()` for ordination tables and figures |
| `getLV(fit, level, rotate, se)` | c | cl | cl | cl | legacy ordination alias; `se = TRUE` (Gaussian-fit z_B/z_W only, `rotate = "none"`) adds per-score standard errors |
| `getResidualCor(fit)` | c | cl | cl | cl | glmmTMB-style residual correlation matrix |
| `getResidualCov(fit)` | c | cl | cl | cl | glmmTMB-style residual covariance matrix |
| `profile_ci_repeatability(fit)` | r | r | r | r | internal withdrawn nonlinear prototype; not exported |
| `profile_ci_phylo_signal(fit)` | c | cl | cl | r | Phase 1b PR #105 |
| `profile_ci_communality(fit)` | r | r | r | r | internal withdrawn nonlinear prototype; not exported |
| `profile_ci_correlation(fit)` | r | r | r | r | internal withdrawn nonlinear prototype; not exported |
| `profile_targets(fit)` | c | cl | cl | cl | Phase 1b PR #109 (drmTMB-style controlled vocabulary) |
| `tmbprofile_wrapper(fit, target)` | c | cl | cl | cl | Phase 1b PR #109 |
| `confint_inspect(fit, parameter)` | c | cl | cl | cl | Phase 1b PR #121 |
| `coverage_study(fit, R)` | c | cl | cl | r | Phase 1b PR #120 |
| `extract_lv_effects(fit, level, type)` | cl | p | p | p | Design 73 C1 extractor for admitted ordinary unit-tier `latent(..., lv = ~ x)` fits; default public output is the axis / CLV coefficient (`alpha`), with `B_lv = Lambda alpha^T` available as the induced trait-scale effect; calibrated intervals remain gated |
| `compare_loadings(fit1, fit2)` | c | cl | cl | cl | legacy; for two-stage cross-checks |
| `compare_dep_vs_two_psi(fit)` | c | r | r | r | legacy task-label (PR #40 logic) |
| `compare_indep_vs_two_psi(fit)` | c | r | r | r | legacy task-label |

The honest `cl` (claimed) labels are the point of this doc:
none of the non-Gaussian, non-binomial regimes have been
walked through the Phase 0B smoke-test layer (parse + fit +
extractor sanity-check) yet. Phase 0B verifies; Phase 0C
revises the validation-debt register accordingly.

## Per-extractor contracts

The contract for each function defines: argument signature,
return-value shape, key invariants, and rotation /
link-residual / OLRE caveats.

### 1. Covariance family

#### `extract_Sigma(fit, level = c("unit", "unit_slope", "unit_obs", "cluster", "cluster2", "phy", "phy_slope", "column_slope", "spatial", "spde_slope"), part = c("total", "shared", "unique"))`

**Structured source strength (STR-RHO-WORKFLOW, partial):** New rho-enabled
trait-intercept fits append `source_strength` to the existing list at `level =
"phy"` or the named single-kernel alias, or `level = "spatial"`. Fields are `term`, `source`, `grouping`,
`mode`, `folded_psi`, `common`, `labels`, `resolved_scale`, `source_diagonal`,
`representation`, `value`, and `status`; estimated fits add descriptive boundary
and weak-signal diagnostics. Existing `Sigma`, `R`, `s`, `level`, `part`, and
`note` contracts remain unchanged. Omitted rho and explicit one add no field.
`Sigma` describes trait covariance, not source correlation. Reconstructing a
particular source covariance requires the same legacy-resolved K and
K_rho = rho K + (1-rho) diag(diag K); extraction never densifies an augmented
precision. Common indep uses its retained scalar trait variance on the diagonal.

For spatial attenuation, `kappa` remains a separate inverse-range parameter.
`source_diagonal` is diag(A_g Q(kappa)^(-1) A_g') at the fitted kappa; no new
normalization is applied. `Sigma` stays on the legacy SPDE parameter scale,
so a location's marginal trait covariance is its source diagonal times Sigma.
The fitted geometry diagnostic is descriptive and bounded to at most 64
deterministically selected locations, with their indices reported. Fixed zero
retains range and warns that diagonal scaling can confound it with trait scale.
The new-rho independent spatial extractor reports diagonal 1/tau^2; legacy
endpoint extractor behavior is unchanged. No dense source matrix is constructed
by printing or extraction. New-rho spatial predictions require known location
identifiers and unchanged coordinates; simulation redraws both spatial fields
and their location-level IID companions before observation replication.

`extract_phylo_signal`, direct `profile_ci_phylo_signal`, `extract_proportions`, and `VP` give typed limitations
for new attenuation. Automatic bootstrap and two-Psi comparison refits also
fail before fitting because their older formula reconstruction omits rho.
Covariance and communality point summaries remain distinct from source strength.
No rho intervals or new spatial variance shares are defined. Raw
`tmbprofile_wrapper()` requests for `eta_structured_rho`, its index, or a
linear combination involving it fail with a typed limitation before profiling.
Estimated metadata includes `nll_score_logit` and `nll_score_rho`, derivatives
of the negative log likelihood. The physical score divides the logit score
by rho(1-rho), using stable complementary weights; it is NA if the divisor
is unrepresentable. This distinguishes a near-boundary logit plateau from
an interior stationary point; these scores do not establish global optimality.

Estimated rank-one plus Psi diagnostics flag fewer than three absolute
standardized loadings above .05 as weak separation, not proof of nonidentification.
This rule does not apply to loadings-only covariance. Total-source and shared
component weakness use a maximum Gaussian variance share below 1e-4, separately;
positive Psi can preserve total source strength when the shared component is weak.
These predeclared heuristics do not remove terms or change rank.

**Return**: ordinary covariance levels return a `T x T` symmetric
positive-semidefinite matrix with row and column names equal to trait labels.
Augmented random-regression levels are explicit shape exceptions:

| Fitted surface | Returned covariance | Return labels |
|---|---|---|
| ordinary `latent(1 + x \| unit)` / `indep(1 + x \| unit)` | interleaved `2T x 2T`, decomposable by `part` | `level = "unit_slope"` |
| legacy/shared `phylo_unique(1 + x \| species)` | shared `2 x 2` intercept-slope block | `level = "phy_unique_slope"` |
| current `phylo_indep(1 + x \| species)` | interleaved `2T x 2T`, `T` independent within-trait blocks | `level = "phy_indep_slope"`, `part = "indep"` |
| `phylo_dep(1 + x1 + ... + xs \| species)` | full interleaved `(1+s)T x (1+s)T` | `level = "phy_dep"`, `part = "dep"` |
| Gaussian `slope(x1 + ... + xP \|\| trait)` / `slope(x1 + ... + xP \| trait)` | named diagonal / full `P x P` `Sigma_predictor`; `K_column = I` | `level = "column_slope"`; `source$type = "ordinary"`; return `Sigma`, `R`, `part`, `predictors`, and `column_labels` |
| Gaussian `phylo_slope(x1 + ... + xP \|\| trait)` / single-bar form | matching diagonal / full `P x P` `Sigma_predictor`; tree / labelled matrix supplies `K_column` | same level; `source$type = "phylo"`, with grouping and aligned response-column labels |
| Gaussian `animal_slope(x1 + ... + xP \|\| trait)` / single-bar form | matching diagonal / full `P x P` `Sigma_predictor`; pedigree, `A`, or `Ainv` supplies `K_column` | same level; `source$type = "animal"`, with grouping and aligned response-column labels |
| Gaussian `kernel_slope(x1 + ... + xP \|\| trait, K = K, name = name)` / single-bar form | matching diagonal / full `P x P` `Sigma_predictor`; labelled dense `K` supplies `K_column` | same level; `source$type = "kernel"`, aligned labels, source name, and matrix-scale provenance |
| Designed `spatial_slope(x1 + ... + xP \|\| trait, mesh = column_mesh)` / single-bar form | matching diagonal / full `P x P` `Sigma_predictor`; unit-diagonal projected-SPDE `K_column` at one unique coordinate pair per response column | same level after implementation; `source$type = "spatial"`, aligned labels, coordinate units, range, and normalization metadata; currently no shipped extractor route |
| legacy/shared `spatial_unique(1 + x \| coords)` | shared `2 x 2` SPDE field block | `level = "spde_base_slope"` |
| current `spatial_indep(1 + x \| coords)` | interleaved `2T x 2T`, `T` independent within-trait field blocks | `level = "spde_indep_slope"`, `part = "indep"` |
| `spatial_dep(1 + x \| coords)` | full interleaved `2T x 2T` field covariance | `level = "spde_dep"`, `part = "dep"` |

The SPDE augmented matrices are on the fitted field-covariance scale; the
returned note gives the marginal-scale conversion. Current Design 79/80
`*_indep` must not be relabelled as the legacy shared `2 x 2` channel.
Response-column `spatial_slope()` is a separate Design 130 contract: its
projected `K_column` has unit diagonal and `Sigma_predictor` owns marginal
coefficient variance.

The `level` argument accepts two conceptually distinct
classes of value. The engine treats both uniformly as
internal $\Lambda$-slot selectors, but users should read
them differently.

**Grouping levels (peer values)** — distinct random-effect
grouping factors:

- `level = "unit"` (default): the full between-unit
  covariance. When phylogenetic or spatial keywords are
  present *at the unit grouping factor* (the canonical
  `unit = species` or `unit = sites` cases), their shares
  are partitions of this level — see
  `extract_Omega()` for the cross-partition integration.
- `level = "unit_obs"`: the within-unit (observation-level)
  covariance.
- `level = "cluster"`: the third-slot cluster-level
  covariance (when a `cluster` argument was provided).

**Within-unit variance-share shortcuts** — kept for direct
engine-internal-slot inspection. Conceptually these are
*parts* of the unit-tier variance, not peers of
`level = "unit"`, in the canonical case where the phylo or
spatial keyword's grouping factor equals `unit`:

- `level = "phy"`: the phylogenetic *share* of the between-
  unit variance, $\Lambda_{\text{phy}}\Lambda_{\text{phy}}^\top
  + \Psi_{\text{phy}}$. Errors with class
  `gllvmTMB_extract_sigma_no_phy` for fits without any
  `phylo_*` term. In the canonical case (`unit = species`),
  this is a partition of `level = "unit"`, not a separate
  grouping level — the distinction matters for users
  coming from the "tier" mental model.
- `level = "spatial"`: the spatial *share* of the between-
  unit variance — same logic. Errors with class
  `gllvmTMB_extract_sigma_no_spatial` for fits without any
  `spatial_*` term.

**Partition within the chosen level** (the `part` argument):

- `part = "total"` (default): $\Sigma = \Lambda\Lambda^\top
  + \Psi$ (shared + unique) *at the chosen level*.
- `part = "shared"`: $\Lambda\Lambda^\top$ alone.
- `part = "unique"`: $\Psi = \text{diag}(\psi^2)$ alone.

"Total" means total within the chosen level, not total
across the model. Cross-level integration is
`extract_Omega()`'s job.

**Invariants**:

- $\Sigma$ is symmetric to numerical precision.
- $\Sigma$ is PSD; eigenvalues $\ge 0$ to numerical
  precision (Gauss + Noether contract).
- The diagonal of $\Sigma_{\text{total}}$ is the sum of
  $\Sigma_{\text{shared}}$ and $\Sigma_{\text{unique}}$
  diagonals.
- For non-Gaussian fits, the diagonal includes the
  per-trait link-residual variance via the `link_residual`
  argument of downstream extractors (this function returns
  the raw model-implied $\Sigma$; link-residual is a
  downstream concern).

**Rotation invariance**: $\Sigma$ itself is rotation-invariant
because $\Lambda\Lambda^\top = (\Lambda Q)(\Lambda Q)^\top$
for any orthogonal $Q$. Tests assert $\Sigma$ identity rather
than $\Lambda$ identity.

#### `extract_Sigma_table(fit, level, part, measure, entries)`

**Return**: a data frame with one row per requested covariance,
variance, or correlation entry. It is a report-ready view over
`extract_Sigma()` or over a `bootstrap_Sigma()` result, not a
second covariance implementation.

Stable columns:

- `estimand`, `trait_i`, `trait_j`, integer indices `i` and `j`;
- `level`, `component`, `matrix`, `estimate`;
- `lower`, `upper`, `interval_method`, `interval_status`;
- `scale`, `validation_row`, `diagonal`, and `triangle`.

`entries = "unique"` returns the diagonal plus upper triangle,
one row per symmetric estimand. `entries = "all"` returns every
matrix cell for heatmaps and plot helpers. `measure = "correlation"`
is allowed only for `part = "total"` because report-ready
correlations should be based on the full
$\Lambda\Lambda^\top + \Psi$ covariance. For fitted-model input,
interval columns are present for table compatibility but deliberately
set to `NA` / `"none"`; interval estimation remains the job of
`extract_correlations()` and `bootstrap_Sigma()`. For `bootstrap_Sigma`
input, the same columns carry bootstrap percentile bounds already
stored in the object, with `interval_method = "bootstrap"` and
row-level `interval_status` values.

Validation-debt rows: `EXT-18` for fitted-model point tables and
`EXT-20` for bootstrap interval rows. Underlying Sigma coverage still
inherits the relevant `extract_Sigma()` / `bootstrap_Sigma()` rows
(`EXT-01`, `EXT-13`, and `MIX-03` for mixed-family fits).

Plot helpers consume the same row schema rather than indexing matrices
directly. `plot_Sigma_table()` draws row-first interval or confidence-eye
views for selected entries (`EXT-19`); `style = "raindrop"` is only a
compatibility alias. `plot_Sigma_heatmap()` draws
matrix-style point-estimate heatmaps from `entries = "all"` rows and
does not display uncertainty intervals (`EXT-27`). Known-truth displays
use `compare_Sigma_table()` plus `plot_Sigma_comparison()` (`EXT-25` /
`EXT-26`).

#### `extract_Sigma_B(fit)` and `extract_Sigma_W(fit)`

Legacy aliases. `extract_Sigma_B(fit) = extract_Sigma(fit,
level = "unit")`; `extract_Sigma_W(fit) = extract_Sigma(fit,
level = "unit_obs")`. Kept for back-compat through 0.2.x;
slated for `lifecycle::deprecate_soft()` in 0.3.0 per Phase
2 export audit (Emmy).

#### `extract_Omega(fit, level)`

**Return**: a `T x T` symmetric matrix representing the
cross-partition integrated covariance — the natural place
where phylogenetic and spatial *shares* re-enter as
partitions of the unit-tier variance rather than as
separate levels. For paired phylogenetic fits with
default `latent()` on the unit grouping factor (or explicit
`latent + unique` compatibility syntax) and `phylo_latent +
phylo_unique` adding a phylogenetically-correlated share to
the same unit-level variance:

$$
\Omega = \Lambda_{\text{phy}}\Lambda_{\text{phy}}^\top
       + \Lambda_{\text{non}}\Lambda_{\text{non}}^\top
       + \Psi
$$

For three-piece fallback fits (when paired is not
identifiable), Ω uses a single non-tier-specific Ψ. See
`docs/design/03-phylogenetic-gllvm.md`.

#### `bootstrap_Sigma(fit, n_boot = 200, level, what, conf, seed, n_cores = 1, progress = TRUE, keep_draws = FALSE, link_residual = c("auto", "none"))`

**Return**: a `list` with elements

- `point_est`: named list of point estimates for the requested
  summaries and levels, such as `Sigma_B`, `R_B`,
  `communality_B`, or `ICC_site`.
- `ci_lower` / `ci_upper`: named lists with empirical percentile
  intervals matching `point_est` shapes.
- `ci_method`: currently `"percentile"`.
- `link_residual`: the link-residual convention used for the point
  estimate and every bootstrap refit summary.
- `conf`, `n_boot`, `n_failed`, `level`, `what`, and optional
  `draws`.

`link_residual = "auto"` matches `extract_Sigma()` and adds
family/link implicit residual variance to non-Gaussian trait
diagonals before computing `Sigma`, `R`, `communality`, and `ICC`.
`link_residual = "none"` returns the fitted model covariance without
link-residual additions. Use `"none"` for validation targets whose DGP
truth is $\Lambda\Lambda^\top + \Psi$ rather than the marginal latent
response variance.

Mixed-family bootstrap is **claimed** — the per-row family
must be preserved in each resample. M1 slice 1.8 in the
function-first roadmap is the validation gate.

### 2. Decomposition family

#### `extract_correlations(fit, method = c("none", "fisher-z", "profile", "wald", "bootstrap"), link_residual = c("auto", "none"), level, entries = c("unique", "all", "offdiag"))`

**Return**: a tidy data frame with one row per requested
upper-triangular trait pair by default and columns `tier`, `trait_i`,
`trait_j`, `correlation`, `lower`, `upper`, and `method`.

Each unordered pair occurs once in fitted trait order, without its reverse
or the diagonal. Unequal sets in `trait_i` and `trait_j` are expected; their
union contains all traits when at least two traits are present. This applies
to ordinal and continuous responses alike. For a symmetric display use
`plot_correlations(..., style = "heatmap")`; for a full matrix use
`extract_Sigma(... )$R`, or request all cells with
`extract_Sigma_table(..., measure = "correlation", entries = "all")`.
Keep `link_residual` identical across these routes.

`entries = "all"` now returns both directions and diagonal rows in the
same correlation schema; `entries = "offdiag"` returns both directions
without the diagonal. The default `entries = "unique"` preserves existing
output exactly. Mirrored uncertainty payloads are copied, not recalculated.
Fixed diagonals have correlation 1, NA interval bounds, method `"fixed"`,
and interval status `"none"`. Non-unique layouts reject an explicit `pair`.
Each requested tier is expanded separately. The point-only Julia bridge
uses the same layouts without enabling interval inference.

The `link_residual = "auto"` default invokes the per-family
link-residual computation (`R/extract-sigma.R`
`link_residual_per_trait()`) before computing Pearson
correlations. This is the latent-scale correlation
guarantee for non-Gaussian fits and is the engine path that
makes mixed-family correlations meaningful.

**Mixed-family contract**: each row's family is consulted
to pick the correct link-residual formula
(see `docs/design/03-likelihoods.md` for the per-family
table). For delta / hurdle families the latent-scale
correlation is defined on the **positive-part residual** as of
2026-07-05 (latent on the positive submodel only; see
`02-family-registry.md` §Hurdle/delta) and reported route-only;
it is NOT auto-rejected (the once-planned
`gllvmTMB_auto_residual_delta_undefined` safeguard was never built).

**Method semantics**:

- `fisher-z`: closed-form Fisher's z-transform CI on the
  fitted Pearson correlation, using the requested `n_eff`
  override or the extractor's tier-specific effective-size
  heuristic. If the automatic tier count is missing or below 4,
  the extractor returns point correlations with `NA` interval
  bounds and `method = "(unavailable)"` rather than substituting
  an arbitrary effective sample size.
- `wald`: backward-compatible alias for `fisher-z`; the
  output `method` column preserves the user's requested label.
- `profile`: accepted for compatibility but stops with
  `gllvmTMB_nonlinear_profile_withdrawn`. The former penalty-based
  `profile_ci_correlation()` prototype is internal research machinery.
- `bootstrap`: bootstrap CI from `bootstrap_Sigma()`.
  Structured tiers that `bootstrap_Sigma()` does not yet
  resample, currently the SPDE spatial tier, return an explicit
  Wald/Fisher-z fallback with a message rather than fake
  bootstrap support.

For structured tiers, `extract_correlations()` inherits the
`extract_Sigma(level = ..., part = "total")` contract. In particular,
`spatial_latent(..., unique = TRUE)` uses
$\Sigma_\text{spde} =
\Lambda_\text{spde}\Lambda_\text{spde}^\top +
\operatorname{diag}(\Psi_\text{spde})$; the low-rank-only
`spatial_latent(..., unique = FALSE)` subset uses
$\Lambda_\text{spde}\Lambda_\text{spde}^\top$ and therefore rank-1
correlations can be mechanically $\pm 1$. Report figures must label
which subset was fitted.

#### `extract_cross_correlations(fit, level = "unit", contrasts = FALSE, link_residual = c("auto", "none"), method = c("point", "bootstrap", "profile", "wald"), conf = 0.95, nsim = 500, seed = NULL)`

**Scope**: this extractor is only for a fitted model containing one
`multinomial()` trait and one or more non-nominal partner traits that share an
ordinary `latent()` tier. It summarizes the association between each partner
and the multinomial trait's whole baseline-category contrast block. It is not
a general correlation extractor for multiple nominal traits, structured
phylogenetic or spatial tiers, or models without the shared ordinary latent
structure. Any level that does not normalize to the ordinary `B` / `unit` tier
fails with `gllvmTMB_cross_level_unsupported`. With
`link_residual = "auto"`, ordinal (probit or logit) partners fail with
`gllvmTMB_cross_auto_ordinal_unsupported`. This is a scope limit, not a double
count: `"auto"` adds the ordinal liability residual exactly once. Latent-scale pairwise covariance remains available through
`extract_Sigma(..., part = "shared", link_residual = "none")`; the one-number
nominal summary should be reported from an admitted non-ordinal partner set.

**Return**: one row per nominal-partner pair. Point output has `nominal`,
`partner`, and `multiple_r`; with `contrasts = TRUE`, it also has the list
column `contrast_r`. `multiple_r` is the reference-invariant multiple
correlation for the full contrast block. Wald or bootstrap requests add
`multiple_r_lower`, `multiple_r_upper`, `multiple_r_method`, and
`multiple_r_interval_status`; with contrasts, the corresponding `contrast_r_*`
columns are also present. Bounds that were not computed remain `NA` and are
labelled `"point"` rather than being presented as another method.

**Method semantics**: `"point"` is the default. `"wald"` uses a Fisher-z
approximation for both summaries and is labelled
`"heuristic_unvalidated"`; it is not a calibrated inference procedure.
`"bootstrap"` uses `bootstrap_Sigma()` for `multiple_r`, while contrast rows
remain point-only, and is labelled `"target_specific_uncalibrated"`.
`"profile"` is retained only as a compatibility token and stops with
`gllvmTMB_nonlinear_profile_withdrawn`: the nonlinear constrained-refit
prototype is not a public interval route. None of these non-point interval
routes has coverage calibration, so users must report the returned method and
status rather than call the bounds profile or validated confidence intervals.

#### `extract_communality(fit, level)`

**Return**: by default a named numeric vector with one entry per trait,
containing

$$
c_t^2 =
\frac{(\Lambda\Lambda^\top)_{tt}}{\Sigma_{tt}},
$$

for the requested `level` (`unit` / internal `B`, `unit_obs` / internal
`W`, or `phy`). For `level = "phy"` the target is phylogenetic-tier
communality, `diag(Lambda_phy Lambda_phy') / diag(Lambda_phy Lambda_phy' +
Psi_phy)`, not whole-model phylogenetic signal. When `ci = TRUE`, the return
is a `data.frame` with columns `trait`, `tier`, `c2`, `lower`, `upper`, and
`method`.

For fitted `gllvmTMB_multi` objects, `method = "profile"` stops with
`gllvmTMB_nonlinear_profile_withdrawn`, while `method = "bootstrap"` runs
`bootstrap_Sigma(..., what = "communality")` and returns the resulting
percentile bounds. For existing `bootstrap_Sigma()` objects that already
contain `communality_B` / `communality_W` / `communality_phy` summaries,
`extract_communality()` reuses the stored point estimates and percentile
bounds without rerunning bootstrap refits (EXT-21). This bootstrap-object path
is intentionally a reporting bridge; it does not compute new intervals.

The companion `plot(type = "communality", boot = boot)` path uses the same
stored `communality` summaries to overlay `c^2` boundary intervals on the
stacked communality / uniqueness bars.

#### `extract_repeatability(fit)`

**Return**: a `data.frame` with one row per trait and
columns `trait`, `R` (the ICC / repeatability), `lower`, `upper`, and
`method`.

For fitted `gllvmTMB_multi` objects, `method = "profile"` stops with
`gllvmTMB_repeatability_profile_withdrawn`; it does not silently fall back to a
different estimand or method. `method = "bootstrap"` runs
`bootstrap_Sigma(..., what = "ICC")` with both the `unit` and `unit_obs`
levels. For existing `bootstrap_Sigma()` objects that
already contain `ICC_site`, `extract_repeatability()` reuses the stored point
estimates and percentile bounds without rerunning bootstrap refits (EXT-22).

The companion `plot(type = "integration", boot = boot)` path accepts a raw
`bootstrap_Sigma()` object and pulls repeatability plus communality intervals
directly for the integration dot-and-whisker panel.

#### `extract_phylo_signal(fit)`

**Return**: a `data.frame` with columns `trait`,
`phylo_signal_H2`, plus the per-trait $\Psi$-share scaled
to the partition. Convention from Adams (2014); see
`docs/design/03-phylogenetic-gllvm.md`.

#### `extract_residual_split(fit)`

**Return**: a `data.frame` with one row per trait and
columns `trait`, `sigma2_d` (distribution-specific
link-residual), `sigma2_e` (OLRE additive residual),
`sigma2_total`. For non-OLRE fits, `sigma2_e = 0` and
`sigma2_total = sigma2_d + 0`.

For Gaussian-identity fits, `sigma2_d = 0` and the OLRE
captures all residual variance.

For Bernoulli with logit link, `sigma2_d = pi^2 / 3 ~ 3.290`.

See Nakagawa & Schielzeth (2010) and Nakagawa, Johnson, &
Schielzeth (2017) for the underlying decomposition.

### 3. Multivariate family

#### `extract_ordination(fit, level = c("unit", "unit_obs", "B", "W"))`

**Return**: an `N x d` matrix of factor scores (latent
positions), where $N$ is the number of unique levels at the
requested tier and $d$ is the rank chosen by the user. Row
names = unit IDs; column names = `"LV1", "LV2", ...`.

**Rotation caveat**: factor scores are rotation-invariant
up to an orthogonal transform of the underlying
$\Lambda$. Pat's request: every helper that returns
loadings or ordinations carries a rotation-disclaimer
caption (`getLoadings()` and `rotate_loadings()` already
warn explicitly).

Design 73 adds a C1
`component = c("total", "mean", "innovation")` argument for
predictor-informed latent-score fits. In that regime, `"mean"` returns
`M alpha`, `"innovation"` returns the fitted innovation `e_hat`, and
`"total"` returns `M alpha + e_hat`. The live C1 surface is ordinary
unit-tier Gaussian plus pure binomial logit/probit/cloglog on the TMB
path, plus a narrow complete-response Gaussian and binomial
logit/probit/cloglog Julia bridge point route. Other Julia bridge rows
still accept only `component = "total"`.

#### `extract_latent_scores(x, level = c("unit", "unit_obs"))`

**Return**: an `n × K` numeric matrix of latent random-effect scores
(innovation / `z_B` or `z_W` modes at `rotate = "none"`), with unit row
names and `"LV1"`, `"LV2"`, … column names. `NULL` when no reduced-rank
term exists at the requested level.

**Dispatch**:

- `gllvmTMB_multi` / `gllvmTMB_va` / `gllvmTMB_julia`: posterior modes;
  identical to `extract_ordination(..., component = "innovation")$scores`,
  `getLV(..., rotate = "none")`, and `ordination_uncertainty()$scores`
  when uncertainty succeeds.
- `gllvmTMB_site_trait_sim` (return value of `simulate_site_trait()`):
  generating draws from `truth$z_B` / `truth$z_W`.

**Not included**: `se`, `cov`, rotation, or sign alignment — use
`ordination_uncertainty()` / `getLV(se = TRUE)` and harness-side logic.

#### `extract_fourthcorner(fit, environment, traits, level = NULL)`

For #1245, read the interaction block of `coef(fit)` and, on request,
`vcov(fit)` (EXT-37, CI-01). Each site measurement must be constant
within unit and each species measurement constant within response.
Only observed rows with positive likelihood weight contribute. Each pair
must have one numeric product in the fitted design. Both `temp:mass` and
`mass:temp` map to `C["temp", "mass"]`.

For q environmental variables and r measured traits, `C` and `terms` are
q by r matrices in the requested order. The latter records the original
coefficient names. The species-by-environment `slopes` matrix is
`TR %*% t(C)`, where `TR` holds measurements in fitted species order.
It excludes main effects and any other interactions. Multiplication by
`t(X)` for the site design X recovers the selected part of the linear
predictor, including when the fit contains latent axes.

With a confidence level, the result adds `level`, the covariance `vcov`
of column-major `as.vector(C)`, and `se`, `lower`, `upper` matrices for C.
The corresponding `slope_se`, `slope_lower` and `slope_upper` matrices use
the full covariance of each row of C. For species trait vector t and
environment k, take indices I = `k, k + q, ..., k + (r - 1) * q`. The slope
variance is `t' V[I, I] t` for V = `vcov`. Measurements are fixed.
The normal intervals are pointwise. Calibration remains untested.

`test-w46-fourthcorner.R` compares a complete and a masked Poisson fit
with GLLVModels.jl at `75a7a9e1`. A separate Poisson GLM checks the
covariance and slope intervals without latent axes.

#### `extract_lv_effects(fit, level = "unit", type = "axis_effect")`

**Status**: C1 extractor for admitted ordinary unit-tier
`latent(..., lv = ~ x)` fits; Wald SEs are available only when
`se = TRUE` yields a positive-definite `sdreport()`.

For `latent(..., lv = ~ x)` fits, this extractor returns the
predictor-informed latent-score effects. The default public return is
`type = "axis_effect"`, a row-first table for the axis / CLV coefficient
`alpha` with columns `level`, `axis`, `predictor`, `estimate`,
`std.error`, `lower`, `upper`, `rotation_status`,
`uncertainty_status`, and `validation_row`. Axis-effect intervals are
conditional on the fitted loading constraint and axis orientation.
`type = "trait_effect"` returns the induced trait-scale slope surface
$B_\text{lv} = \Lambda\alpha^\top$ with columns `level`, `trait`,
`predictor`, `estimate`, `std.error`, `lower`, `upper`,
`uncertainty_status`, and `validation_row`. Axis-scale `std.error`
values are copied from the fixed-parameter `alpha_lv_B` block when
available; trait-scale `std.error` values are copied from the TMB
delta-method `ADREPORT(B_lv_unit)` output. Both are labelled
`wald_sdreport_no_ci_validation` because coverage calibration remains
target- and regime-specific. Narrow Julia bridge `X_lv` rows return
point-estimate `alpha_lv`/`lv_effects` rows unless a retained Wald
payload is present; bridge interval payloads are reader plumbing only
until the named Julia bridge CI rows pass.

**Cross-fit comparison (Ayumi Mizuno, urbanisation_map #13)**:
`axis_effect`'s rotation-dependence is intrinsic to latent-variable
identifiability -- the same axis indeterminacy documented for
`extract_loadings()`/`getLoadings()` above -- not a defect, and raw
`alpha` from two fits is not directly comparable without alignment.
For cross-fit comparison, prefer `type = "trait_effect"`
($B_\text{lv}$), which is rotation-invariant by construction. If the
axis-scale representation is specifically required, the mean latent
score $\mathbf X_s\boldsymbol\alpha$ rotates exactly as
`rotate_loadings()`'s `scores` do -- $\boldsymbol\alpha\mathbf T$ for
the `T` returned by `rotate_loadings(fit, level, method)$T` (checked
numerically to reconstruct the rotated mean score to machine
precision). There is no separate exported helper for this composition;
`rotate_loadings()` rotates `Lambda` and `scores` only, so aligning
`axis_effect` across fits must be assembled by hand from its `T` and
`extract_lv_effects()`'s `estimate` column.

#### `getLoadings(fit, level = "unit", rotate = c("none", "varimax", "promax"))`

**Return**: a `T x d` matrix of loadings ($\Lambda$). Row
names = trait labels; column names = `"LV1", ..., "LVd"`.

`rotate = "varimax"` applies a post-fit orthogonal rotation, ordered by shared
variance and sign-anchored for interpretation; the rotated $\Lambda$ satisfies
$\Lambda_{\text{rotated}}\Lambda_{\text{rotated}}^\top =
\Lambda\Lambda^\top$. `rotate = "promax"` applies an oblique rotation for users
who deliberately want correlated latent axes.

#### `rotate_loadings(fit, level, method)`

**Return**: a `list` with elements `Lambda` (rotated
loadings), `scores` (rotated latent scores), `T` (rotation matrix),
`axis_variance`, `axis_order`, `axis_sign`, and `anchor_traits`.

#### `extract_rotated_loadings_table(fit, level, method, loading_scale)`

**Return**: a data frame with one row per trait and latent
axis. Stable columns are `level`, `trait`, `axis`, `loading`,
`abs_loading`, `axis_variance`, `axis_share`, `rotation`,
`order_axes`, `sign_anchor`, `anchor_trait`, and
`loading_scale`.

The function is a row-first view over `rotate_loadings()`, not
a second rotation implementation. It uses the same rotation
method, shared-variance axis ordering, and sign-anchoring
rules as `plot(type = "ordination")`. `loading_scale = "raw"`
returns the fitted loading scale; `loading_scale =
"standardized"` divides each trait's loading by the square root
of that trait's model-implied total variance, matching
`plot(type = "ordination", standardize_loadings = TRUE)`.
`axis_variance` and `axis_share` are computed from the rotated
raw loading matrix before optional standardization because
those values define the axis-ordering convention.

Validation-debt row: `EXT-28`. Covered tests rebuild the
matrix from tidy rows, assert varimax covariance invariance
under ordering and sign flips, and check explicit anchor-trait
signs.

#### `loading_ci(fit, level, method, loading_scale)`

**Return**: a data frame with one row per trait and latent axis.
Stable columns are `trait`, `axis`, `estimate`, `se`, `lower`,
`upper`, `method`, `loading_scale`, `pinned`, `pd_hessian`, and
`ci_status`. The estimate, SE, bounds, and any downstream
`null_region` decision always share the recorded loading scale.

`loading_scale = "raw"` targets the fitted `Lambda` entries.
`loading_scale = "standardized"` targets
`rho[t,k] = Lambda[t,k] / sqrt(Sigma_total[t,t])`, using the same
model-implied total variance as
`extract_rotated_loadings_table(loading_scale = "standardized")`.
Its covariance is the full numerical delta result
`J_rho %*% cov.fixed %*% t(J_rho)`: covariance among axes and
uncertainty in fitted `Psi` or parameter-dependent link residuals
are included. Marginal raw-loading SE rescaling is not an accepted
substitute.

Raw `wald` and raw `profile` retain their existing targets.
`wald_asym` is Fisher-z Wald on standardized `rho` only, and its
bounds remain in `(-1, 1)`. Standardized profile intervals are
refused because the current profile fixes raw `Lambda` rather than
the derived total-variance ratio. A data-dependent rotation used by
the constraint suggester remains a documented first-order
approximation: the fitted rotation matrix is held fixed while the
complete standardized-loading vector is differentiated.

`pinned = TRUE` records that the raw loading was fixed by
`lambda_constraint`. Raw pinned intervals collapse to the point.
The corresponding standardized loading may still have nonzero
uncertainty through its denominator; reliability calls nevertheless
remain `NA` because the row is a constraint, not an inferential
selection.

Validation-debt row: `CI-13`. The deterministic algebra and routing
are covered; empirical coverage of standardized Wald / Fisher-z
intervals remains uncertified.

#### `getLV(fit, level = "unit", rotate = c("none", "varimax", "promax"), se = FALSE)`

Legacy alias for `extract_ordination(fit)`. Kept through
0.2.x; slated for `lifecycle::deprecate_soft()` in 0.3.0.

**`se` argument (added Design 06-follow-up, 2026-07-25; no NAMESPACE
change — `se` is a new argument on the existing export):**

- **Return contract.** `se = FALSE` (default): unchanged, a bare `n x d`
  matrix (behaviour-preserving). `se = TRUE`: a `list(scores, se)`, where
  `scores` is that same matrix and `se` is an `n x d` matrix of identical
  shape and `dimnames`, so `se[i, k]` is always the standard error of
  `scores[i, k]`. This mirrors `extract_ordination()`'s own
  `list(scores, loadings, row_id)` shape (reusing the `scores` field name)
  rather than switching to the long-format `data.frame` used by
  `loading_ci()` / `extract_lv_effects()`, because `getLV()`'s contract is
  "the same matrix, optionally with uncertainty attached" — not a per-row
  tidy table.
- **Computation.** Reads `sqrt(sd_report$diag.cov.random[idx])` for the
  `z_B` (`level = "unit"`) or `z_W` (`level = "unit_obs"`) block of the
  fit's TMB `sdreport()`, and reshapes with the identical
  `matrix(nrow = d, ncol = n)` then transpose convention
  `extract_ordination()` uses for the point estimates. `diag.cov.random`
  is already computed by every `sdreport()` call with random effects
  (independent of `getJointPrecision`), so `se = TRUE` costs no extra
  `sdreport()` call. Verified during development to agree with an
  independent route — inverting the fit's full joint precision matrix
  (`TMB::sdreport(getJointPrecision = TRUE)`) and reading the diagonal of
  the same block — to machine precision (`dev/getlv-score-se-RESULTS.md`).
- **Guards, each a typed error rather than a silently wrong number:**
  `rotate != "none"` with `se = TRUE`
  (`gllvmTMB_getLV_se_rotated_unsupported`: rotation changes score
  covariance, not propagated); predictor-informed `latent(..., lv = ~ x)`
  fits at `level = "unit"` (`gllvmTMB_getLV_se_lv_predictor_unsupported`:
  the score mean's own uncertainty is not yet propagated);
  `engine = "julia"` bridge fits (`gllvmTMB_getLV_se_julia_unsupported`:
  no native `sdreport`); a fit with no `sd_report`
  (`gllvmTMB_getLV_se_no_sdreport`: refit with
  `gllvmTMBcontrol(se = TRUE)`, the default). A non-positive-definite
  Hessian returns `NA` standard errors with a `cli_warn`, matching
  `loading_ci()`'s existing convention, rather than erroring.
- **Ordering hazard.** The `z_B` / `z_W` random-effect block is flattened
  column-major from a `(d x n)` matrix, so consecutive runs of `d` values
  belong to the SAME unit — not the same axis. Swapping `nrow`/`ncol` in
  the reshape is dimensionally silent (same `n x d` output shape) but
  reads entirely wrong (unit, axis) pairings; this is exactly the
  class of bug `tests/testthat/test-getlv-se.R` is built to catch (it
  constructs the wrong reshape explicitly and asserts it disagrees with
  the correct one).

### 4. Family-specific extractors

#### `predict_missing(fit, type)` and `imputed(fit, rows, se)`

`predict_missing()` returns one row per masked response cell. Its stable fields
are `original_row`, `model_row`, the available unit / cluster / trait identity
columns, and `est`. For explicit long input, `original_row` is the supplied
long-data row. For a `traits()` wide-data call, it is the supplied wide-data
row before stacking; `model_row` remains the internal stacked-cell row.
Synthetic placeholder grouping columns are not returned.

`imputed()` returns one row per missing predictor level (or every level with
`rows = "all"`). Its stable fields are `variable`, `level`, `level_id`,
`original_row`, `model_row`, `observed`, `estimate`, `std_error`, `source`, and
`uncertainty_status`. `level` and `level_id` are the public join key. The row
fields are latent-level ordinals and are not general data-row keys. Binary
`estimate` is the conditional probability of state 1; ordered and unordered
routes return only their one-number public summaries, not per-level
probability vectors.

#### `extract_cutpoints(fit)`

**Return**: a `T x (K - 1)` matrix of ordered cutpoints
where $K$ is the number of ordinal categories. Defined only
for fits where at least one trait has
`family = ordinal_probit()`. Errors with class
`gllvmTMB_extract_cutpoints_not_ordinal` otherwise.

Covered for ordinal-probit traits, including mixed-family fits
where only some traits are ordinal. Non-ordinal fits fail loudly
with the class above rather than returning an empty or ambiguous
threshold table.

#### `extract_proportions(fit)`

Delta / hurdle conditional probability. **Reserved** for
0.3.0+ because delta families are deferred (vision +
registry). The function exists for parity with sdmTMB but
its return value is undefined under the current engine.

#### `extract_ICC_site(fit, link_residual)`

Legacy; superseded by `extract_repeatability()`. Kept
through 0.2.x.

### 5. Profile-CI routes and internal prototypes

The public release distinguishes admitted direct/simple profile routes from
withdrawn nonlinear penalty-profile prototypes. Only
`profile_ci_phylo_signal()` below remains exported as a derived simple route.
The repeatability, communality, correlation, and proportion helpers are
internal research machinery and do not license public intervals.

#### `profile_ci_repeatability(fit, trait_idx, level)` (PR #105)

Internal prototype only. Public repeatability profile requests stop with
`gllvmTMB_repeatability_profile_withdrawn` because the prototype targeted a
diagonal-companion ratio rather than canonical full-Sigma repeatability.

#### `profile_ci_phylo_signal(fit, trait_idx, level)` (PR #105)

Same shape as `profile_ci_repeatability()`.

#### `profile_ci_communality(fit, ...)` (PR #120)

Internal prototype only. Public communality profile requests stop with
`gllvmTMB_nonlinear_profile_withdrawn`.

#### `profile_ci_correlation(fit, trait_pair, level)` (PR #122)

Internal prototype only. Public correlation profile requests stop with
`gllvmTMB_nonlinear_profile_withdrawn`. This includes the former spatial and
augmented selected-entry canaries; a heavier constrained-refit smoke test alone
cannot restore them.

#### `profile_targets(fit, ready_only = FALSE)` (PR #109)

**Return**: a `data.frame` with columns `parm`,
`target_class`, `dpar`, `term`, `tmb_parameter`, `index`,
`estimate`, `link_estimate`, `scale`, `transformation`,
`target_type`, `profile_ready`, `profile_note`.
drmTMB-style controlled vocabulary; consulted by
`confint(fit, method = "profile")`.

#### `tmbprofile_wrapper(fit, target, ...)` (PR #109)

Low-level wrapper around `TMB::tmbprofile()` consulted by
`profile_ci_*()` and `confint_inspect()`.

#### `confint_inspect(fit, parameter, method)` (PR #121)

**Return**: a `data.frame` of (parameter grid, deviance,
excess-over-threshold) + a ggplot showing profile shape.
Used by `profile-likelihood-ci.Rmd` to visualise profile-curve anatomy and
distinguish natural boundaries, unavailable endpoints, and numerical failure.

#### `coverage_study(fit, R, families, dims)` (PR #120)

**Return**: a `list` with elements `coverage_matrix`,
`bias_matrix`, `runtime_summary`. The Phase 1b ≥ 94 %
empirical-coverage gate is realised by this function.
M3 milestone close gate consumes it.

### 6. Glue extractors

#### `getResidualCor(fit)` and `getResidualCov(fit)`

glmmTMB-style residual correlation / covariance matrices.
Used by users coming from `glmmTMB::VarCorr()` for API
familiarity. Identical to `extract_correlations(fit)` and
`extract_Sigma(fit, part = "unique")` modulo presentation.

### 7. Legacy comparison helpers

#### `compare_dep_vs_two_psi(fit)`, `compare_indep_vs_two_psi(fit)`, `compare_loadings(fit1, fit2)`

Two-stage cross-check helpers documented in
`docs/design/03-phylogenetic-gllvm.md`. Function names
retain the legacy "two_psi" task label per PR #40 logic;
math prose uses Ψ notation. These are kept through 0.2.x
and revisited in Phase 2 export audit.

### 8. Coevolution extractors (Design 65)

Added with the cross-lineage coevolution engine (#494) and the
salvage of the module/diagnostic layer (gllvmTMB #500). All are
point-estimate only — no uncertainty, rank-selection, in-engine
ρ estimation, or null-threshold calibration (stated in the return
`note`). Status: `partial` (register COE-03/COE-04).

#### `extract_coevolution_modules(fit, level, row_traits, col_traits, scale = c("shape", "effect"), n_modules = NULL, tol)`

Module / community decomposition of the cross-lineage covariance.
`fit` must be a `gllvmTMB_multi`; `level` is the kernel level
(e.g. `"cross"` for a `kernel_latent(..., name = "cross")` fit, or
the named source tier). Reads the shared covariance via
`extract_Sigma(level, part = "shared")`, takes the
`row_traits × col_traits` cross-block, and returns an SVD-based
module decomposition. **Returns** an object of class
`gllvmTMB_coevolution_modules` (a list): `R` (the
`row_traits × col_traits` cross-correlation matrix, named),
`modules` (data frame: `component`, `module`, `singular_value`,
`squared_share`), `row_axes` / `col_axes` (per-module axis tables),
`level`, `scale`, `row_traits`, `col_traits`, and `note`. `scale =
"effect"` rescales by the level ρ. Recovery-tested on the shipped
`coevolution-kernel-example.rds` (`test-coevolution-modules-salvage.R`).

#### `diagnose_kernel_separability(..., thresholds = c(near_orthogonal = 0.25, high = 0.70))`

Pre-fit diagnostic: Frobenius-style similarity between two or more
**dense fixed kernel matrices** (same dimensions). **Returns** an
object of class `gllvmTMB_kernel_separability` (a list): `similarity`
(symmetric tier × tier matrix, unit diagonal), `pairs` (data frame:
`level_1`, `level_2`, `similarity`, `overlap_class`,
`recommendation`), `thresholds`, and `note`. High overlap means
component-specific Γ_shape separation is weak evidence — report one
network-conditioned covariance unless simulations justify the split.
Pure-R; no fit required.

## Rotation-invariance contract

Per `docs/design/03-likelihoods.md` and the
rotation-disclaimer captions Pat flagged 2026-05-14: any
extractor whose return value depends on $\Lambda$ identity
(not $\Lambda\Lambda^\top$) is rotation-ambiguous. The
contract:

| Extractor | Rotation-invariant? | Convention |
|-----------|---------------------|------------|
| `extract_Sigma`, `extract_Sigma_B`, `extract_Sigma_W`, `extract_Omega` | ✅ yes | uses $\Lambda\Lambda^\top$ |
| `extract_correlations` | ✅ yes | derived from $\Sigma$ |
| `extract_communality`, `extract_repeatability`, `extract_phylo_signal`, `extract_residual_split` | ✅ yes | partition of $\Sigma$ |
| `extract_fourthcorner` | ✅ yes | Uses only the fixed interaction coefficients and their covariance. |
| `bootstrap_Sigma` | ✅ yes | resamples $\Sigma$, not $\Lambda$ |
| `getLoadings`, `rotate_loadings` | ❌ no | $\Lambda$ identity; warn |
| `extract_ordination`, `getLV` | ❌ no | factor scores; warn |
| `extract_lv_effects(type = "trait_effect")` | ✅ yes, after Design 73 implementation | reports $B_\text{lv} = \Lambda\alpha^\top$ |
| `extract_lv_effects(type = "axis_effect")` | ❌ no, after Design 73 implementation | raw `alpha`; warn |
| `compare_loadings` | partial | uses Procrustes alignment |

The rotation-disclaimer caption (Darwin's rotational-
ambiguity enforcement) is added to every rotation-variant
helper's roxygen and to every article that prints loadings
or ordinations. The Phase 1c article-port pass enforces
this.

## Link-residual contract

For non-Gaussian fits, the latent-scale per-trait residual
variance is added to the diagonal of $\Sigma$ when
`link_residual = "auto"` is consulted. The covered
extractors that surface this argument:

- `extract_correlations(fit, link_residual = "auto" | "none")`
- `extract_ICC_site(fit, link_residual = "auto" | "none")` (legacy)
- Internally, all `extract_*()` that read the diagonal of
  $\Sigma$ for OLRE / repeatability / phylo-signal /
  communality computations consult `link_residual_per_trait()`
  in `R/extract-sigma.R`.

**Auto-safeguard** (`check_auto_residual()`, PR #104):

- Does NOT error on delta / hurdle families (the once-planned
  `gllvmTMB_auto_residual_delta_undefined` safeguard was never
  built; delta is handled route-only as of 2026-07-05).
- Warns when ordinal-probit family is present (the latent
  residual is fixed to 1 by construction; `auto` is OK
  but `none` is cleaner).
- Errors when a single trait mixes incompatible families
  (binomial + Poisson on the same trait).

## Boundary statements — what extractors do NOT do

The honest scope-boundary discipline (Pat + Rose + drmTMB
team pattern) requires every extractor doc to state what it
does NOT do. From this contract:

- **No fitted-value computation**: `predict.gllvmTMB_multi()`
  is the entry point for fitted values; extractors return
  parameters / their transformations.
- **No fitted-scale / response-scale conversion**:
  `extract_*()` always returns on the latent (link) scale.
  Response-scale fitted values belong to `predict(type = "response")`,
  which dispatches by row / trait for mixed-family fits.
- **No probability-output for delta / hurdle**:
  `extract_proportions()` is reserved for the post-CRAN
  delta-family extension.
- **No mixed-family latent-scale correlation for delta /
  hurdle**: the two-scales problem makes this undefined; see
  vision item 5 boundary statement.
- **No rotation-pinning**: `rotate_loadings()` provides
  post-fit varimax / promax for users who want a fixed
  rotation, but the engine does not pin $\Lambda$ during
  fitting; the rotation chosen at fit time is identifiability-
  algorithm-dependent.
- **Derived uncertainty is route-specific**: point, Wald/Fisher-z, bootstrap,
  and retained simple-profile support must be read separately. Nonlinear
  penalty profiles for repeatability, communality, correlation, and proportion
  are withdrawn and are not the canonical uncertainty path.
- **No automatic dispatch on `confint(fit, parm,
  method = "profile")` for arbitrary parameters**: only the
  parameters listed in `profile_targets(fit, ready_only =
  TRUE)` have a defined profile path; others error with
  `profile_note != "ready"`.

## Cross-references

- `docs/design/00-vision.md` — vision item 5 (mixed-family
  latent-scale correlations restricted to non-delta
  families); audience scope.
- `docs/design/01-formula-grammar.md` — Status map listing
  which keyword combinations the parser accepts; the
  extractor table here mirrors that vocabulary.
- `docs/design/02-family-registry.md` — per-family
  link-residual rule; delta-family deferral.
- `docs/design/03-likelihoods.md` — per-family likelihood
  contracts; link-residual formulas; mixed-family per-row
  routing.
- `docs/design/03-phylogenetic-gllvm.md` — paired vs
  three-piece phylo fallback for `extract_Omega()`.
- `docs/design/04-random-effects.md` — random-slope cap
  for M1; coverage of `extract_*()` on random-slope fits
  is M1-scoped.
- `docs/design/05-testing-strategy.md` — test layers per
  extractor; what counts as `covered`.
- `docs/design/35-validation-debt-register.md` (Phase 0A
  step 7) — the row-by-row ledger linking advertised
  extractor capability to test evidence.

## Persona-active engagement

- **Emmy** (lead): S3 surface coherence. Owns the
  return-value contract for each extractor; signs off on
  any new extractor's argument signature and return shape.
  Owns `lifecycle::deprecate_soft()` decisions for legacy
  aliases.
- **Fisher** (lead): statistical-inference semantics. Owns
  the link-residual contract, the profile-CI extractor
  semantics, the rotation-invariance contract for derived
  quantities.
- **Curie** (review): test-fixture cross-check. Each
  extractor's coverage cell in the matrix above maps to a
  `tests/testthat/test-*.R` file with concrete assertions;
  Curie audits this mapping in Phase 0B.
- **Boole** (review): extractor-vs-keyword consistency.
  Every keyword that produces an estimable parameter has a
  defined extractor path; Boole audits the keyword-grid x
  extractor matrix for completeness.
- **Rose** (review): validation-debt audit. The honest
  `claimed` labels in the coverage matrix above feed
  directly into the validation-debt register.
- **Pat** (review): applied user-facing return-value
  clarity. Every return-value contract that prints to the
  console needs a clear S3 print method (Phase 1c).

Ada (orchestrator) confirms alignment between this doc and
the vision's "user-first / transparent / reproducible"
principles.

## How this doc grows

This is the contract surface as of 2026-05-16. The doc
grows in three ways:

1. **New extractors** added with each milestone (M1 mixed-
   family rigour; M2 binary IRT extras; M3 reproducible
   coverage). Every new extractor adds a row to the
   coverage matrix and a per-extractor section in this doc.
2. **Coverage promotions** as Phase 0B walks `claimed`
   cells to `covered`. The matrix above is the audit input;
   Phase 0B's after-task report attaches a diff against
   this matrix.
3. **Deprecations** as Phase 2 export audit retires legacy
   aliases (`extract_Sigma_B`, `extract_Sigma_W`,
   `extract_ICC_site`, `getLV`, the comparison helpers).
   Each retirement adds a `lifecycle::deprecate_soft()`
   layer and updates the matrix to reflect the new public
   surface.

This doc is **not** a roxygen replacement. Every extractor
function still carries full roxygen with `@param` + `@return`
+ `@examples`. This doc is the cross-extractor consistency
contract.
