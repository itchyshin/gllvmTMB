# gllvmTMB (development version)

* **Stricter input checks:** many functions now stop with a message, and a suggested next step, on input that they used to accept without a word. The changes most likely to affect existing code are listed here.
    * **Kernel uniqueness priors:** `kernel_psi_sd_prior` together with `aghq =` now stops. Before, the fit used the Laplace approximation and warned that AGHQ had not run (refs #2215).
    * **Seeds:** `simulate()`, `bootstrap_Sigma()` and other functions that restore the random-number state still take any single value that `set.seed()` can turn into an integer, such as `1.5` or `"42"`, but now stop on a vector of several values (before, only the first was used). `residuals()` and `predictive_check()` still take a vector and use its first value, as before. `make_mesh()` takes a single value that `set.seed()` can read, but now stops on a factor. `simulate_unit_trait()`, `simulate_site_trait()`, `bootstrap_ci_lv_effects()` and the named-kernel bootstrap in `confint()` need one whole number or `NULL` (refs #2243, #2242, #2223).
    * **Phylogenetic trees:** for trees shorter than 1, the check that a tree is ultrametric is stricter. Root-to-tip distances that differ by more than about 0.012% of the height now stop, even if the difference itself is tiny (refs #2212).
    * **Pedigrees:** an individual recorded as its own parent now stops (refs #2212).
    * **`confirmatory_lambda()`:** an anchor on a loading that `loads_on` sets to zero now stops; before, the anchor replaced the zero. A numeric or factor anchor works as before when its value read as a species name and as a row position (a factor's level code) picks the same species; when they differ, or the position does not exist, it now stops. Duplicate names in `loads_on`, fractional axis numbers, and factor axis numbers whose label and level code differ (or whose label is not a number) also stop. With `anchors = NULL`, an axis whose only group has no species now warns and gets no anchor, where it stopped before (refs #2213).
    * **`lambda_constraint`:** infinite or text entries, and two names for the same level (such as `unit` and `B`), now stop (refs #2213).
    * **`simulate_unit_trait()` and `simulate_site_trait()`:** variances must not be negative, and `sigma2_*` must have length 1 or one value per trait. Before, a `sigma2_*` vector of another length was recycled; `psi_B` and `psi_W` still are. A `family` other than Gaussian stops; before, it was ignored and Gaussian data were returned. `Cphy` must be symmetric with a positive diagonal; before, a matrix of zeros gave species effects that were only numerical noise (refs #2223).
    * **`compare_temporal()`:** candidates must have the same responses, and the same series, time, replicate and trait in each row. Row names are not compared. Times are compared by their order within each series, so a recoded time column still matches; series under another column name are compared by which rows share a label (refs #2210).
    * **`profile_cross_rho_ci()`:** negative deviance differences, or a profile with only one distinct `rho`, now stop (refs #2242).
    * **Fixed-effect priors:** blank coefficient names, priors on duplicated model-matrix columns, `NaN` degrees of freedom, a table column that holds a matrix of several columns, and `REML` other than one `FALSE` now stop (refs #2214).
    * **Trees, pedigrees and meshes:** blank tip labels, self-loops, internal nodes without children, a wrong `Nnode`, repeated `id`, `dam` or `sire` columns, malformed inbreeding coefficients, repeated coordinate column names, a matrix for `convex` or `concave`, and hand-built meshes that are malformed or have missing or repeated row labels now stop (refs #2212, #2208).
    * **Other simulator inputs:** fractional counts, logical intercepts or loadings, a one-column matrix in place of a vector, and a coordinate matrix with the wrong number of rows or with fewer than two columns now stop. So do counts given as a factor, list or data frame; missing or infinite intercepts, slopes, loadings or variances (before, the data held `NA` or `NaN`); several values for `mean_species_per_site` (before, only the first was used); and a `spatial_range` that is not one finite positive number. Extra coordinate columns are still allowed. With `spatial_range`, all coordinates must otherwise be finite numbers (numbers stored as text and logical columns work as before, though not both in one data frame), so `Inf`, non-numeric text, factor, list, complex and raw input stop (refs #2223).
    * **Temporal terms:** a left side other than `0 + trait`, a missing time column, a grouping that is not one column name, or malformed `structure`, `d` or `unique` now stop; `compare_temporal()` also stops on duplicate or blank candidate names and a non-finite objective or AIC (refs #2210).
    * **Structured `rho`, hurdle responses and cross kernels:** some duplicate or unsupported terms, missing or repeated source labels, a precision that is asymmetric by more than rounding, infinite hurdle responses, duplicate metric names, empty kernels, and repeated or blank level names now stop (refs #2217, #2241, #2242).
    * **Repeatability, scores, plots and printed tables:** infinite or reversed bootstrap bounds, bootstrap trait names that do not match the fit, non-finite latent scores, a missing or infinite loading estimate, a missing `pinned` flag or axis label, and reversed limits now stop (refs #2218, #2245, #2243).
    * **Loading plots:** `plot_loadings_confidence_eye()` now stops on a negative standard error, on a `ylim` that is not two different numbers in increasing order (before, reversed limits flipped the axis and other lengths were ignored), and on a `conf_level` outside 0 to 1 when `null_region` is used, because the label then showed a wrong percentage. `plot_rotated_loadings()` now stops on a displayed `axis_share` below 0 or above 1 (before, 60 was labelled "6000%"), on logical loadings or shares, on missing or infinite loadings, and on `order_axes` text that is not true or false (refs #2245).
    * **`profile_cross_rho()`:** a metric named `relative_logLik`, `delta_deviance` or `is_best` is still replaced by the column of that name from the profile, now with a warning. A fractional convergence code or a `pd_hessian` that is not true or false is recorded as `NA` (refs #2242).
    * **Coordinates and mesh cutoffs:** `add_utm_columns()` now stops when the transformation does not give finite coordinates, as with latitude and longitude reversed (before, it returned `NaN`). `make_mesh()` stops on `convex = TRUE`, which needs a number. Because an integer `cutoff` is now applied, a large one can leave locations outside the mesh and stop (refs #2208).
    * **Single values:** some flags, choice strings and limits elsewhere now refuse a matrix or array; pass a plain value (refs #2245, #2266, #2267, #2268, #2269, #2221).
* **Changed names:** `make_cross_kernel()` now takes level names from the column names when a kernel has column names but no row names. Before, it used `H1`, `H2`, ... or `P1`, `P2`, ... (refs #2242).
* **Changed intervals:** a Wald interval for a variance proportion or a random-slope standard deviation is now `NA` when its standard error is zero, as for a proportion of exactly 0 or 1. Before, it could be an interval of zero width. This includes a proportion of exactly 1 in a latent random-slope fit, which had bounds of 1 and 1. When the covariance matrix of the estimates is unusable (a missing or infinite entry, or a negative variance, as in some fits whose Hessian is not positive-definite), the Wald intervals for variance proportions and those from `extract_communality()` are now `NA`, and the estimates are still given. Wald intervals from `extract_repeatability()` are not changed by this rule. Before, such fits could get numeric bounds, some of which looked ordinary (refs #2224).
* **Changed plots:** `plot_loadings_confidence_eye()` now reads a `pinned` column of 0 and 1 as false and true. Before, the numbers were used as row positions, so the wrong loadings could be drawn as pinned (refs #2245).
* **More accepted input:** `make_mesh()` now applies an integer `cutoff` such as `10L`; before, it was silently ignored and every distinct location became a mesh vertex, so refit models that used one. `add_utm_columns()` now works on `sf` objects (refs #2208).
* **Printed tables:** `print()` of a covariance table now uses `max_rows` and `title`; before, both were ignored and every row was shown. A value that cannot be used is still ignored (refs #2243).
* COM-Poisson blocked rank selection now checks its internal inputs and fit objects, and its errors say what to do next. A unit column holding `NaN` now stops with an error; it used to become a group called "NaN".

* **New option, off by default:** `gllvmTMBcontrol(newton_polish = TRUE)` polishes, with up to five Newton steps, a fit with both a between-unit and a within-unit term that stops clearly short of its optimum. It acts only when the scaled gradient is above 0.05 and the predicted gain is above 0.001 log-likelihood units, and holds collapsed standard deviations fixed. Without it, fits are unchanged. In the case that prompted it, a Gaussian fit with a response on a large scale stopped 0.01 log-likelihood units short while reporting convergence (refs #872).
* New `extract_fourthcorner()` shows how a measured species trait changes the
  response to an environmental variable. It returns the interaction
  coefficients, the slope each species gets from them and, with `level =`,
  approximate Wald intervals. It reads an existing fit, so current results do
  not change. Scope: numeric interactions in long-format fits from the TMB
  engine; factor contrasts are not expanded, the slopes leave out main
  effects, and the coverage of the Wald intervals has not been checked
  (refs #1245).
* **Changed results:** a fit with an intercept-only spatial field whose practical range (`sqrt(8) / kappa`) is below 2% of the coordinate-domain diameter (below 0.02 coordinate units if the mesh coordinates are missing), or whose kappa is not finite and positive, now has `convergence_status = "boundary"` and is no longer reported as converged, so `logLik()` and `AIC()` warn. `check_gllvmTMB()` adds a `spatial_range_collapse` row for every intercept-only spatial fit. Estimates are unchanged. Spatial terms with random slopes (`1 + x | coords`) are not screened (refs #1933). `anova()` no longer gives a chi-square p-value for released fixed-effect zeros when either fit is flagged this way (its `test` column reads `"refused"`).

* **Changed results:** `VP()` and `extract_proportions()` now count intercept-only spatial fields (`spatial_rr` / `spatial_diag`, `shared_spatial` / `unique_spatial`) and temporal states (`temporal_rr` / `temporal_diag`, `shared_temporal` / `unique_temporal`), so the residual and other shares of such fits are smaller than before. A spatial field is left out, with the omitted-component warning, when its fitted range `sqrt(8) / kappa` is below 2% of the coordinate diameter or below the mesh spacing (median edge length), because the range-to-variance conversion does not hold there. `plot(type = "variance")` and the proportion confidence intervals include the new components. `extract_proportions(include_vp_components = TRUE)` also adds the `(1 | group)`, `propto` and multi-kernel columns (refs #1728).

* **Changed simulations:** `simulate()` now draws new spatial fields for `spatial_unique()`, `spatial_indep()`, `spatial_dep()` and `spatial_latent()` terms with a random slope (`1 + x`), and for `spatial_slope()`. Before, it reused the fitted fields, with a warning, so simulated responses varied too little, and `bootstrap_Sigma()` intervals for other tiers of the same fit may have been too narrow; recompute those (refs #750).

* `extract_communality()` now includes the shared observation residual `sigma_eps^2` for Gaussian and lognormal `latent(..., unique = FALSE)` fits, and `check_gllvmTMB()` / `gllvmTMB_diagnose()` flag Gaussian latent Heywood uniqueness shares below `1e-3` (refs #2289).
* Parametric bootstrap refits (`bootstrap_Sigma()` and loading CIs) now stop with a clear message on right-censored `censored_poisson()` fits instead of refitting uncensored draws (refs #2177).
* `gllvmTMB_wide()` now accepts a uniform non-`NA` weight matrix when the wide response matrix contains `NA` entries (refs #2133).
* `suggest_lambda_constraint(..., convention = "pin_top_one")` now warns that a `+1` anchor adds an extra restriction, and suggested column orders now first minimise the number of rows with no estimable loading (Refs #1585).
* **Changed suggestion:** `suggest_lambda_constraint()` and `suggest_lambda_constraints()`, with `convention = "varimax_threshold"` or `"wald_retention"`, now reorder the columns of the returned matrix (keeping their labels) when the original order would leave a trait with no estimated loading in `gllvmTMB()` and another order avoids it. They used to warn and return the original order; with more than seven factors no reordering is tried and they still warn (refs #1585).

* **Faster fits, same model:** simple Gaussian fits, by maximum likelihood or `REML = TRUE`, now use exact second derivatives to search for the optimum. In simulated data with 20 and 40 traits, 200 units and two latent axes, whole default fits with standard errors took a quarter to a sixth of the time with REML, and about half to two thirds with maximum likelihood. This applies to complete, unweighted data with one row per trait and unit and one ordinary `latent()` or `dep()` term as the only covariance term; other fits, and very large ones, are unchanged. Estimates agree up to the optimiser's tolerance. When a small dataset has several local optima, the new search can stop at a different one from before, in either direction; more starts (`n_init`) reduce that risk for both. `gllvmTMBcontrol(gaussian_hessian = FALSE)` gives the earlier search.

* **Faster maximum-likelihood fits:** Gaussian fits no longer work out a standard error for every trait-by-unit effect when the model is fitted. `getREsd(fit, "diag_unit")` works them out when you ask for them, with the same values. That call now takes longer. In simulated data with 40 traits and 200 units, a whole fit with standard errors took 0.8 seconds instead of 9.4.

* **Faster standard errors:** simple Gaussian fits that use the exact search now also use its exact second derivatives for the standard errors. In simulated `REML = TRUE` fits with 40 traits and 200 units, that step took about 0.3 seconds instead of about 6.6; the gain for maximum likelihood is small. Standard errors agree with the earlier ones where the data determine the parameter. For a trait variance estimated at zero, the standard error of its log can differ, and it is not meaningful either way. In some such fits every standard error used to be missing; they are now given.

* **Faster search:** simple Gaussian fits that use the exact search now also use exact formulas for the likelihood and its slope while searching. TMB confirms both at the end; if it cannot, that start is searched again as before. In simulated `REML = TRUE` fits with 40 traits and 200 units, a whole fit took 2.1 seconds instead of 3.8.

* **More starts for small data sets:** simple Gaussian fits that use the exact search and have at most 1000 observations now try 10 starting points by default instead of 3. Small data sets often have several optima, so some fits will reach a higher log-likelihood and give different estimates. `gllvmTMBcontrol(n_init = 3)` gives the previous number of starts.

* **Changed results:** when one column was named for two of `unit`, `unit_obs`, `cluster` and `cluster2`, a term on that column was entered in the model twice. `extract_Sigma()` and related functions could then report only part of the variance, and standard errors could be missing. Each term is now entered once, for the first of those groupings that the column fills. The pair `unit` and `cluster` was already correct. Refit models that used another pair before relying on their variances.

* **Changed predictions:** `predict()` with `newdata` now includes the random slopes of `phylo_latent(1 + x | species)` and `animal_latent(1 + x | id)`. Before, it left them out, with a warning, so those predictions should be recomputed. Species not in the fit get no phylogenetic contribution. With `unique = TRUE` the separate companion slope part is still left out, and `predict()` still warns (refs #1138).

* **Changed results:** a `phylo_vcv` or `phylo_tree` supplied to `compare_dep_vs_two_psi()` or `compare_indep_vs_two_psi()` now replaces the phylogeny stored on the fit, as the help says. A matrix supplied for a fit made with a tree used to be ignored. Older fits without a stored phylogeny used to stop even when one was supplied, and now work.

* **New error:** `latent()` and `dep()` on the `cluster` grouping now stop with a message. Before, `latent()` there was fitted without its loadings, and `dep()`, `latent(unique = FALSE)` and `latent(1 + x | ...)` were left out of the model, all without a message. Refit any such model: use `indep()` on that grouping for separate trait variances, or make it the `unit` grouping for covariance between traits.

* A random-effect or covariance-structure term with a minus sign, such as `- (1 | batch)` or `- latent(...)`, now stops with an error (class `gllvmTMB_subtracted_covstruct`). It used to be added to the model as if written with `+`.

* **New error:** two `latent()` terms on the same grouping, or two `spatial_latent()` terms, now stop with a message. Before, only the first was fitted and the second was ignored without a message, so `latent(..., d = 1) + latent(..., d = 2)` gave the `d = 1` model. Use one term, with `d` set to the total number of latent variables.

* A prior table row that names a `trait` or `kernel` for anything other than `unique_variance` now stops with an error. On loading rows the choice used to be ignored, and the prior was applied to all of them.

* **New error:** a variance term written twice on one grouping now stops with a message. This covers `indep()`, `dep()`, `(1 | group)`, `spatial_indep()` and `spatial_dep()`. Before, only the first `indep()` counted, so `indep(..., common = TRUE) + indep(...)` was fitted with one shared variance. A repeated `(1 | group)` was entered twice, and its two variances could not be told apart. Keep one of the terms and refit.

* `pedigree_to_A()` now stops when an individual ID is missing or empty. A missing ID used to give a relatedness matrix that was wrong, for example with founders related to each other.

* `rotate_loadings()` now works when a trait has all its loadings fixed at zero; it used to stop with an error about infinite or missing values. The rotation, loading-uncertainty and ordination-ellipse helpers also check their inputs and say what is wrong.

* **Corrected iteration count:** `fit$opt$iterations` and `fit$opt$passes_accepted` were twice the true number for fits that use the default optimizer, `nlminb`. Estimates are unchanged.

* `aghq_psi_profile()` (Poisson only) now stops with a clear message, and says what to try, when a fit has non-finite parameters.

* **New check:** `check_gllvmTMB()` now warns when a covariance term has more parameters than any data could determine, in the new `covariance_parameters_*` rows. Four traits with `latent(d = 2)`, for example, have 11 parameters for a covariance matrix with 10 distinct entries. Such fits could pass every earlier check. The covariance matrix can still be used; the separate loadings and unique variances cannot. Kernel, spatial, temporal and random-slope terms are not counted yet.

* `gllvm::ordiplot()` now finds the method for a `gllvmTMB()` fit even when
  gllvm was not available while gllvmTMB was being installed. `R CMD check
  --as-cran` installs it that way. Before, `gllvm::ordiplot()` found no method
  in that case.

* `meta_V(V = V)` in the model formula now supplies the sampling-covariance
  matrix to the fit automatically. You no longer need to repeat the same matrix
  as `known_V = V`. Before, a call without `known_V` stopped with an error. An
  explicit `known_V` is still the matrix used; if the formula's `V` differs, a
  warning now says so (refs #2157).

* **Wrong results for some category labels, please recompute:** a `multinomial()` response with a colon inside a category label (for example "a:b") was split into the wrong traits when its other categories did not share the part before the last colon. `extract_Sigma()` and `extract_Omega()` with `link_residual = "auto"` then left out the pi^2/6 covariance between such contrasts, and so gave wrong correlations; `extract_cross_correlations()` and `bootstrap_Sigma(what = "cross_corr")` reported one trait as two; and the multinomial row of `check_gllvmTMB()` judged the parts separately. `predict()` and `fitted()` gave the right numbers with a cut label (trait `m:a`, category `b`) for every label with a colon. The model fit itself was right, so there is no need to refit. Data that were expanded by hand into contrast rows, with contrast names that lack the common `<trait>:` part (for example `alpha`, `beta`), were affected in the same way: `extract_Sigma()` gave a residual covariance of 0 between the contrasts and now gives pi^2/6, `extract_cross_correlations()` reported each contrast as a trait, and `check_gllvmTMB()` judged each one separately. All other labels give the same results as before.

* `predict_missing()` now gives the right `original_row` for fits with a `multinomial()` trait. In wide `traits()` data with two or more multinomial columns it could be the row of another unit. In a long family list it could be wrong for the multinomial trait; in any family list, wide or long, it could be wrong for the other traits. The unit and trait columns and the predictions were right, so only results joined back to the data by `original_row` need to be redone. Long data in which `multinomial()` is the only family were not affected. A fit that was saved by an earlier version did not keep the rows: `original_row` is then `NA`, with a warning (class `gllvmTMB_multinomial_original_row_unknown`), and a refit gives it. For data that were expanded by hand, `original_row` is now the row of those expanded data for every trait; it used to be the observation number for the multinomial trait.

* A `multinomial()` trait in data that were expanded into contrast rows by hand (with the columns `.multinom_group_` and `.multinom_L_`) now stops with a clear message (class `gllvmTMB_multinomial_contrast_rows`) when the rows of an observation are not next to each other, a contrast row is missing or repeated, two observations share a number, the response is missing in only part of an observation, the response is not coded 0 and 1, or the rows of an observation differ in unit or in `weights`. Shuffled rows used to crash R, and the other cases could give a wrong likelihood without a warning. With unequal `weights` only the weight of the first contrast row counted, so refit such a model with the weight of each observation repeated on all its contrast rows. `?multinomial` describes these rules. The order of the contrasts within an observation does not matter. `predict(type = "response")` now works for such data when `multinomial()` is the only family; the baseline category is then `NA`, because its label is not known. Data with the original categorical response are not affected.

* A `multinomial()` fit in which two traits would get the same contrast name, for example trait `m` with category "a:b" beside trait `m:a` with category "b", now stops with a message that names the clash.

* **Wrong predictions, please recompute:** `predict()` and `fitted()` ignored `re_form` for fits in which every trait is `multinomial()`. With `re_form = ~0` (or `NA`, `0`, and the alias `re.form`) they returned the prediction with random effects, without a warning, for `type = "link"` and `type = "response"`. They now return the fixed-effects-only prediction. Calls without `re_form`, and models without random effects, give the same numbers as before. The response values are category probabilities with the random effects at zero, not averages over the random effects.

* **Wrong predictions, please recompute:** `predict(type = "response")` and `fitted()` were wrong for a family list that contains `multinomial()`. All rows of the other traits (ordinal, Gaussian, counts, binary) were pooled into one softmax and returned as tiny probabilities, under the name of the first of them. Each of those rows now gets the prediction of its own family, with `category = NA`: the expected category for an ordinal trait, the mean for the others. With `type = "link"` the values were right, but `category` repeated the trait name; it is now `NA` for those rows. These fits also ignored `re_form`; it is now used. The multinomial rows of the default call, the fits themselves, `simulate()` and `residuals()` were not affected, and neither are fits without such a list. `predict_missing(type = "response")` on a fit with a `multinomial()` trait now stops with a message that points to `predict()`; it used to stop with an R error about row numbers.

* **Wrong results, please refit:** `ordinal_probit()` and `ordinal_logit()` fits of wide `traits()` data were wrong when the response columns were factors with different `levels()`. The columns were stacked into one factor with all levels in order of first appearance, and the codes of that factor were fitted. With `a` (levels low, high) and `b` (levels low, mid, high) the order became low, high, mid, so `b` was fitted with high below mid, often without a warning. With unrelated labels, the second column's codes started after the first column's, which left empty categories (this case did warn). Estimates, cutpoints, loadings and log-likelihoods of such fits can all be wrong, for the other traits too when they share a random effect. This affects every release from 0.2.0 to 0.9.3. Each trait is now coded by its own column's levels in their own order. Refit any wide ordinal model whose factor columns do not all have identical `levels()`; if the levels of the shorter column are the first levels of the longer one (1 to 3 beside 1 to 5), the old codes were right. Integer-coded columns, and columns that share one set of levels, were not affected and give the same results as before. In long data the categories are still the `levels()` of the response column, so check their order if that column was made by combining factors with different levels (refs #1397).

* Related changes for factor responses. Ordered-factor columns with different levels now work in `traits()`; they used to stop. A family list of ordinal families with one `multinomial()` now accepts a factor response; it used to stop with an unrelated error, labels such as "1" could crash R, and labels "0" and "1" could return a fit that had not converged, with absurd estimates. The `multinomial()` baseline in such a wide fit is the first level of its own column. A single `multinomial()` fit of `traits()` columns now stops when the columns are factors with different levels, or text, and their observed categories differ; it used to add contrasts for categories that a column never shows. If one category was only not observed, give every column the same `levels()` in the same order and choose a `baseline` that every column has observed; the contrast for the unobserved category is then not estimable. If the sets of categories truly differ, fit separate models, which share no latent term. Integer columns, and columns that declare the same levels, do not stop. An ordinal response given as text such as "low" now stops with a message that asks for a factor with its levels in order; it used to stop with an internal error (refs #1397).

* **Changed interval:** `confint()` with the default `method = "profile"` now gives `NA` for a limit when the profile falls below the fitted objective, by more than 5% of the cutoff, before it reaches the cutoff. It could return a finite limit far from the estimate: -17.8 for an intercept estimated at 0.006 with a Wald standard error of 0.40 in the reported case. The warning (class `gllvmTMB_confint_unbounded`, as before) now gives the reason for each `NA` profile limit: the profile likelihood is flat on that side, the search stopped below the cutoff, or the profile reached a lower objective than the fitted model. It also says that `method = "wald"` limits come from the curvature at the estimate only and can stay finite on a flat likelihood. In the reported case, two ordinal traits with one observation per unit and one latent factor, the exact likelihood is flat along a ridge, because an intercept is not identified separately from its loading, so `NA` is the right answer and a finite Wald limit would be too narrow. The same rule applies to variance and dispersion parameters profiled through `confint(parm = )` and wherever `tmbprofile_wrapper()` or its bound rule is used: `tmbprofile_wrapper()` itself, `confint_inspect()`, `profile_temporal()`, the profiles and profile intervals for repeatability and phylogenetic signal, and the internal profile interval for variational fits. Only `confint()` states the reason in a warning; `confint_inspect()` now lists `"below_fit"` in `diagnostics`. Limits from profiles that do not fall below the fit are unchanged, and the default method is unchanged (refs #1924).

* **Changed interval:** for fits with an `ordinal_probit()` or `ordinal_logit()` trait, `tidy(fit, "fixed", conf.int = TRUE)` and `confint(fit, method = "wald")` now give `NA` for the Wald limits of a fixed effect whose profile likelihood falls below the fitted objective, with a warning (class `gllvmTMB_wald_profile_below_fit`). `tidy()` also gives `NA` for that standard error and `inference_status = "profile_below_fit"`. Before, both reported finite Wald limits next to `NA` profile limits. To find these rows, the two calls now profile each fixed effect of an ordinal fit, so they take longer (refs #1924).

* An `ordinal_probit()` or `ordinal_logit()` trait whose response is a factor with unused top levels, for example an ordered factor with levels 1 to 5 and no 5, now warns at fit time (class `gllvmTMB_ordinal_unused_top_level`) and names the unused levels, as an empty middle category already did. `check_gllvmTMB()` shows an `ordinal_unused_top_level_<trait>` row with status `WARN`. The fit itself is unchanged: it still uses the largest observed category as K. Integer-coded responses do not say how many categories were intended, so they still give no warning; `?ordinal_probit` says so. In wide `traits()` input each trait is judged on the levels of its own column. If the unused level is not expected, remove it with `droplevels()` on that column, or in long data on the response if no other trait uses the level; otherwise supply integer codes 1 to K or read the warning as information (refs #1397).

* **Changed status:** an `nbinom1()` trait whose estimated dispersion is 0.001 or less is now reported as a boundary fit. `Var(y) = mu * (1 + phi)`, so a dispersion near zero is the Poisson limit: the trait shows no overdispersion beyond what any random effects in the model already carry, and `poisson()` with the same random effects gives essentially the same fit. The data themselves can still be overdispersed. `fit$fit_health$convergence_status` is `"boundary"` and `converged` is `FALSE`; such fits used to be `"converged"`, or `"degenerate"` when the standard error of the dispersion was not finite. `boundary_params` names the trait, `check_gllvmTMB()` gives a `WARN` row `boundary_phi_nbinom1_<trait>` that says to refit the trait with `poisson()`, and `logLik()`, `AIC()` and `BIC()` warn as for other boundary fits. The cut-off is the new `check_gllvmTMB()` argument `phi_nbinom1_floor_thresh`. In a simulation of 7200 trait fits without random effects no fit at or below it gained more than 0.003 log-likelihood units over Poisson, and no trait with a true dispersion of 0.5 or more was flagged at 200 or 1000 units. With a latent term the random effect can take up the overdispersion, so traits with a true dispersion of 0.5 to 2 are flagged fairly often (at 200 units with `latent(d = 1, unique = FALSE)`, 28 of 60 fits of the high-mean trait at 0.5). No other family has its simpler model at a dispersion of zero. Estimates and standard errors do not change (refs #1831).

* The joint species distribution article, the AGHQ Bernoulli article and `?extract_correlations` now call binary results computed with `link_residual = "auto"` liability-scale correlations and communality, the name `?extract_Sigma` and `?extract_repeatability` already use (de Villemereuil et al. 2016, Eq. 24). They used to say latent scale, which in that paper is the scale without the link variance. Wording only; no number changes (refs #1276).

* **Changed results:** the default interval for phylogenetic signal was wrong for fits that combine `phylo_latent(species, d, unique = TRUE)` (or the older `phylo_latent()` plus `phylo_unique()`) with `indep(0 + trait | species)`. `extract_phylo_signal(ci = TRUE)`, `confint(fit, parm = "phylo_signal")` with its default `method = "profile"`, `profile_ci_phylo_signal()` and `profile_phylo_signal()` profiled a ratio that left out the shared phylogenetic variance, so the interval could exclude the reported `H2` (for example 0 to 0.001 for an `H2` of 0.65). Recompute every phylogenetic-signal interval from such a fit that was labelled `"profile"`, or that came from `confint()` without `method = "wald"` or `method = "bootstrap"`. These fits now get the delta-method Wald interval for the reported `H2`, labelled `"wald(numeric)"`, with a message saying so. When such a fit has no usable standard errors the call stops with an error that points to the bootstrap, where it used to return limits. `profile_phylo_signal()` stops with an error of class `gllvmTMB_phylo_signal_profile_unavailable` that points to `confint()`. Point estimates, and intervals asked for with `method = "wald"` or `method = "bootstrap"`, are unchanged. Separately, fits in which `phylo_indep(0 + trait | species)` and `indep(0 + trait | species)` are the only species-level terms now get a profile-likelihood interval and curve, with `H2` held exactly at each candidate value. This holds with or without site-level terms, with `unit` on the species column or not, and with `indep(..., common = TRUE)`. These fits used to get the Wald interval under the profile request, so their default interval changes too. A profile limit that cannot be found is `NA`, with a warning that gives the reason. If a refit shows that the fitted model is not at its maximum, for example because it never left its starting values, all limits are `NA`. With `indep(..., common = TRUE)` the likelihood can have several maxima, and a better solution can still be missed, so limits there are not guaranteed to be exact. With few species, limits from maximum likelihood cover too rarely: in a small simulation with 40 species (339 datasets), 95% intervals held the true value in 79% to 94% of datasets. For Gaussian fits `REML = TRUE` largely repairs this (95% to 98.5% on the same data, from a separate REML likelihood for one trait at a time), and more species help only slowly (see `?profile_ci_phylo_signal`).

* `extract_phylo_signal()` now warns (class `gllvmTMB_phylo_signal_omitted_term`) when the model has a `phylo_scalar()`, `(1 | species)` or species-level random-slope term, because the variance of such a term is not in `H2`. Point estimates are unchanged. No profile interval or curve is given for these fits: the interval is the labelled Wald one.

* `column_coef()`, `phylo_coef()`, `animal_coef()`, `kernel_coef()` and
  `spatial_coef()` are now the recommended way to give each Gaussian response
  column its own random intercept or slope. The older `slope()`, `phylo_slope()`,
  `animal_slope()`, `kernel_slope()` and `spatial_slope()` still work, without a
  warning. The formula keyword grid article and the help pages show the matching
  new call for each. Keep `rho = 1` when you replace `phylo_slope()` or
  `kernel_slope()`, because the new helpers estimate `rho` otherwise. For other
  families, and for groups that are not the response columns, keep using
  `phylo_slope()` or `animal_slope()` with a grouping column on the right. The
  errors for wide `traits()` data now say to write a common fixed slope as
  `shared(x)` (refs #1277).

* `model.frame()`, `terms()`, `model.matrix()` and `df.residual()` now work on
  `gllvmTMB()` fits. The frame has one row per response cell the fit used,
  and holds the fixed effects only: no offset, weights or latent variables.
  `df.residual()` is `nobs(fit)` minus the number of parameters, a convention
  that ignores latent variables. Because it is no longer `NULL`, functions such
  as `lmtest::coeftest()` now use a t test instead of a z test, so their
  p-values are larger in small samples (refs #1900, refs #1901).

* The message from `extract_Sigma()` about the link residual added to each trait
  now lists one trait per line. It used to run the list together in one
  paragraph. The returned values are unchanged (refs #1580).

* Names that contain `{` or `}` no longer break messages. With a trait called
  `a{b}`, `gllvmTMB()` could stop on a binary response and `extract_Sigma()`
  could stop when it listed the link residuals, both with the error
  "object 'b' not found". Other messages that quote a trait, level, column or
  R error had the same fault. They now print the name as you wrote it.

* When the tree given to `phylo_coef()` misses a trait, the error now names the
  missing trait. It used to stop with "object 'helper' not found".

* `block_V()` now stops when `sampling_var` contains an infinite value, which
  used to give `Inf` and `NaN` entries in the covariance matrix. Drop such rows
  before calling it (refs #2126).

* When a missing fixed covariate stops a temporal `gllvmTMB()` fit, the error
  now names the covariate and the first affected series and time. Fits that ran
  before still run (refs #1866).

* The `formula` column of `anova()` now shows the formula given to
  `gllvmTMB()`, with a rank `d` shown as a number, instead of the fixed effects
  only. Fits that differ only in rank can now be told apart. When ranks were
  chosen for you, it shows the formula of the chosen fit, which can be worded
  differently from yours. The test statistics are unchanged (refs #2011).

* A malformed `pedigree =` in an `animal_*()` term now stops with the pedigree
  error instead of reporting that `phylo_vcv` is missing. A fit whose
  relationship matrix comes from another source, such as `phylo_vcv =`, still
  runs as before (refs #1981).

* The argument checks behind `extract_Gamma()`,
  `predict_cross_covariance()` and `extract_coevolution_modules()` now say
  what to pass; the first line of each error is unchanged (refs #1247).

* Some `select_lv()` calls now stop with an error instead of choosing a rank.
  This happens when the compared ranks were fitted by different methods
  (Laplace, or quadrature with other nodes or another loading ridge), because
  their information criteria are not comparable. It is common with binary
  responses under the default settings. The
  error lists the method of each rank. You can fit one rank that you choose
  yourself, compare only the lower ranks that share a method with a smaller
  `d_max`, or ask for quadrature without a ridge at every rank with
  `gllvmTMBcontrol(aghq = 9, aghq_ridge = Inf)`, which is slow and can fail to
  converge, above all from rank 3. `gllvmTMBcontrol(aghq = FALSE)` makes every
  rank a Laplace fit, but on binary responses its loadings can become extremely
  large, so check them first.
  `criterion = "bic_sites"`, which `latent(d = "auto")` uses, already stopped on
  such fits, but told you to check responses and unit identifiers. It now says
  that the methods differ, or that a loading ridge or prior is the reason. The
  result has a new element `engines` with the method of each rank.

* **Changed results:** `temporal_indep()`, `temporal_dep()` and `temporal_latent()` terms in a formula now read their arguments as the function signatures say, including by position. Before, an unnamed argument was ignored, so `temporal_indep(0 + trait | series, time = t, "ou")` silently fitted AR1. Earlier fits written with an unnamed `"ou"` were AR1 and should be refitted. An unnamed time column and shortened argument names are now accepted, and an unknown argument now stops the fit instead of being ignored.

* `select_lv()` called on a fitted model, or without `formula`, `data` or `d_max`, now stops with a message that names the argument and shows `select_lv(formula, data, d_max = ...)`. It used to give R's "argument is missing, with no default" (refs #2002).

* `predictive_check(type = "stat_grouped")` now draws each simulated band on its own group. Bands could sit on another group's position when the group order differed from text order, for numeric ids and for factors, including the default grouping by trait when its levels are not alphabetical.

* `bootstrap_Sigma()`, the other refits and `predict_missing(se_route = "boot")` now find objects used in the model formula where the original fit found them, for example `pw` in `I(x^pw)` defined inside your own function. Before, the refits failed, or silently used a same-named object from the global workspace.

* `confint()` now stops with an error for fractional indices in `parm`, such as `"Lambda:1.9,1"`. They used to be cut to whole numbers, giving the interval for another element without a message.

* `chibar2_pvalue()` now returns a finite p-value for very large `q` (1030 or more) instead of `Inf` or `NaN`. Results for ordinary `q` are unchanged.

* `vcov(fit, corr = TRUE)` now gives `NA` in the row and column of a coefficient whose estimated variance is zero or negative. It used to show 1 on the diagonal, with `NaN` elsewhere in the row and a warning (refs #1943).

* Starting values for models with several latent axes now keep every loading when two leading traits have almost identical loadings. This applies to the loading rotation and to the SVD restart; a small nonzero loading could be dropped before. Only starting values are affected.

* `loading_profile()` now stops, with class `gllvmTMB_loading_profile_fixed_entry`, when `entries` names a fixed loading (pinned by `lambda_constraint` or fixed at zero by the model). It used to replace the fixed value with each grid value and so profile a different model. `entries = NULL` still skips fixed loadings.

* Wald intervals for phylogenetic signal are now `NA` when the model cannot be evaluated on either side of an estimate. The derivative used to be taken as zero, which could give a falsely narrow interval. When only one side fails, a one-sided difference is used.

* Hurdle negative binomial (GLLVModels.jl `fit_hurdle_nb_gllvm()`) is recorded as a known parity gap, not a supported mapping: Julia fits one shared NB2 size, `truncated_nbinom2()` fits one per trait, and the Laplace curvature differs. A skipped test, `test-parity-jonly-hurdle-nb-known-gap.R`, carries the reason (#2063).

* A regression test matches GLLVModels.jl's hurdle Poisson fit using separate `binomial()` and `truncated_poisson()` fits. It checks the joint log-likelihood and the shared covariance, and the mapping covers only this case: one latent factor on the positive counts, a separate presence intercept for each trait, and Laplace integration (#2063).

* When a fit has no standard errors, or only non-finite ones, the error from `vcov()`, `confint()`, `extract_communality()`, `extract_repeatability()`, `extract_phylo_signal()` and `suggest_lambda_constraint()` is now headed by a function you can call, not an internal helper such as `.confint_require_sdreport()`. For communality, proportion and phylogenetic-signal Wald intervals on a fit without standard errors, the message now also says to run `standard_errors(fit)` or to use `method = "bootstrap"` (refs #1580).

* **Changed status:** a fit with a variance held exactly at its lower limit of zero now reads `"boundary"` in `fit$fit_health$convergence_status` when the optimiser converged. It used to read `"not_converged"`, because the gradient check counted the positive gradient that such a variance has at a valid optimum. This applies to the Psi variances of the exact two-kernel Gaussian route (`known_sigma_eps = 0`) and to any parameter held by a limit given in `optArgs`. Other variances (phylogenetic, spatial, unit level) are fitted on the log scale, have no limit at zero, and are not affected. The check now uses the gradient projected onto the limits, so `fit_health$max_gradient`, `sanity_multi()` and `check_gllvmTMB()` report that value, and the new `fit_health$active_bounds` names the parameters held by a limit. A parameter on a limit whose gradient points back into the allowed region still counts, so a fit that failed still reads `"not_converged"`. Estimates are unchanged.

* `gllvmTMB()` now gives one warning (class `gllvmTMB_exact_copy_rows`) when rows of the data you supplied are exact copies of another row: the same value in every column, the same weights or trial counts if you gave `weights`, and the same value in every vector that the formula takes from outside the data. For wide `traits()` input the rows compared are the wide rows, before they are stacked, so two rows that agree in one trait and differ in another, or have it missing, are not copies. The copies are still fitted, each as a separate observation, and the warning lists the first rows. Replicated data do not warn: rows that differ in any column, such as a visit number, are not copies, and when any unit and trait holds two different response values, repeated rows are taken as replicates. Some real double entries are therefore not reported: a row entered twice in data that have a row-number column, or in data that also hold replicates. Nothing is checked when `known_V` is given, when a column is a matrix or a list, or when the coordinates of `mesh` are not columns of the data. `select_lv()` gives the warning once for the whole sweep. Functions that refit a fitted model do not repeat it: cross-validation, `loading_profile()`, `suggest_lambda_constraint()` and the two-Psi cross-checks. Estimates are unchanged (refs #1907, #1951).

* `BIC()` and the `bic` column of `select_lv()` now take their sample size from the observed rows that enter the likelihood with positive weight. `nobs()` is unchanged: it counts every observed response, including a row with weight zero, and does not count a masked response. No current fit changes value, because the two counts differ only for an observed row with weight zero, and a fit with such a row on a non-binomial trait is still refused by `logLik()` and `BIC()` as a weighted objective. `aicc` in `select_lv()` keeps `nobs()` (refs #1905).

* Fixed terms wrapped in `I()` that call a function from another package, such as `I(splines::ns(x, 2))`, now work in `gllvmTMB()` formulas. They used to stop with "use of NULL environment is defunct" (refs #1967).

* `confint()` now warns that `link_residual` is ignored without evaluating the extra arguments, so the warning also appears when the value passed would itself fail. The intervals are unchanged (refs #1588).

* When a phylogenetic term's species have the integer labels 1 to n and the tree or matrix has other names, the error now says how to line them up if the data came from `simulate_site_trait(Cphy = )`, where species `i` is row `i` of `Cphy`. `?simulate_site_trait` says the same. Which calls stop is unchanged (refs #1995).

* **Changed results for Gaussian responses in tiny units, please refit:** when a term with one row per observation already takes up the residual (an `indep()` term at the observation level, or the default `latent()` when each unit has one observation per trait), the residual SD is fixed at 1/1000 of the SD of the response. It was never allowed below 1e-6. A Gaussian response with an SD below 1e-3 therefore got a larger residual than intended. With an SD near 1e-5 trait SDs could be a few per cent too small; near 1e-6 they could be far too small, or zero, with wrong correlations. The lower limit is gone for Gaussian traits, and the printed note gives the value used. Lognormal traits keep it, because their residual is on the log scale, so their fits do not change. Other fits do not change either. For a Gaussian response with an SD below 1e-3 every restart is now run twice, first in the units of the response and then in units of its SD, and the best converged restart is kept. This applies to maximum-likelihood fits with that fixed residual SD, only Gaussian traits, the default `nlminb()` optimiser and no bounds or `scale` of your own; `restart_history` marks the second set `"(sd units)"`. Before, some such fits stopped at a worse optimum with a success code or gave an error, and the result could differ between computers. The second set can only raise the log-likelihood, but where it does the estimates change, and these fits take longer. It does not make the result independent of the units: some models, mostly with a phylogenetic or kernel term, reach a higher log-likelihood in tiny units than the same data do at ordinary scale, because they start from different places. Models with a random slope in a `dep()` or `indep()` phylogenetic or spatial term, `phylo_scalar()`, a temporal term, a `latent()` term with `lv =`, or `REML = TRUE` get no second set, and their result can still depend on the units. If the optimiser reports a failure, the fit stops; the error says to divide the response by its SD. In maximum-likelihood fits with only Gaussian traits, a restart whose log-likelihood is higher than the model allows is no longer selected (#2050).

* `betabinomial()` accepts only the logit link. The beta-binomial likelihood uses a logit mean, so `link = "cloglog"` stops in the constructor and, if a family object still carries that link, in `gllvmTMB()`. Both messages name `link = "logit"`. Binomial models can still use cloglog (refs #2052).
* A covariance keyword written with empty brackets, such as `phylo_indep()`, `spatial_latent()` or `temporal_indep()`, now stops with an error that names the keyword and shows how to write it, instead of "subscript out of bounds". A first argument without a bar, such as `indep(unit)` or `dep(trait)`, is now reported under the keyword you wrote instead of an internal name such as `diag()` or `rr()` (refs #1960).

* `extract_Sigma(level = "spatial")` on a fit with `spatial_indep(common = TRUE)`, `spatial_scalar()` or `spatial_unique()` now stops with a message that names that term and says where the field scale and the range are in `fit$report`, as it already did for `spatial_indep()`. It used to say only that the fit has no `spatial_latent()` term (refs #1934).

* **Changed return value:** when the Hessian is not positive-definite (`pdHess = FALSE`), `confint(method = "wald")` for a parameter named by its `profile_targets()` label, such as `sigma_eps` or `Lambda_B_packed[2]`, now gives `NA` limits with a warning, as the fixed effects already do. It used to return finite limits without a warning. `confint(method = "profile")` for fixed effects and these parameters keeps its numbers and now warns (class `gllvmTMB_profile_nonpd_hessian`) that the fit should be checked (refs #1944).

* **Changed status:** a random-slope fit (`phylo_*()`, `animal_*()` or `spatial_*()` with `1 + x`) that has an estimated correlation beyond 0.995 in absolute value between two of its random coefficients is now reported as a boundary fit: the correlation is named in `fit$fit_health$boundary_params` and `check_gllvmTMB()` gives a `WARN` row. If the optimiser converged, `convergence_status` is `"boundary"`; it used to be `"degenerate"` or `"converged"`. Estimates are unchanged (refs #1831).
* `simulate_unit_trait()` and `simulate_site_trait()` now stop with a message that names the argument when the requested design has no rows, for example `n_sites = 0`. They used to fail with an unclear base R error (refs #2131).

* `simulate_unit_trait()` now accepts one residual variance per trait in `sigma2_eps` and uses each trait's own value. It used to apply the first value to every trait, while the returned `truth` listed the whole vector. Any length other than 1 or `n_traits` is now an error. Results for a single value are unchanged (refs #2130).

* `simulate_site_trait()` now adds exactly zero spatial effect to a trait whose `sigma2_spa` is zero. It used to add noise with a standard deviation of 1e-4. The random numbers are still drawn, so all other effects keep the same values for a given `seed` (refs #2129).

* `?gllvmTMBcontrol` now says that the BFGS fallback does not help zero-inflated families, and which `fit_health` fields to judge such a fit by (refs #1808, #1330).

* `?gllvmTMB` now describes `weights` correctly for non-binomial rows. They multiply each row's log-likelihood, as in `glmmTMB()`, not as in `lme4::lmer()`. The help no longer suggests `1 / variance` for unequal Gaussian variances, says what `sigma_eps` estimates, and says that with a latent or random term the scale of the weights changes the loadings and variances, so weights should have mean 1. Fits are unchanged (refs #1718).

* **Changed behaviour:** `gllvmTMB()` now stops, with class `gllvmTMB_phylo_insufficient_species`, when a phylogenetic, animal or kernel term is fitted to data with only one species (or individual, or kernel level). The message names the term you wrote. With one level the shared effect is a constant for each trait and cannot be told apart from the trait intercepts, yet the fit used to report convergence (refs #1937).
* Wald intervals for phylogenetic signal now use the exact chain-rule derivative of the signal instead of a fixed forward step. When a loading and the trait standard deviations were all near zero, the step was as large as the values themselves and the derivative could be wrong by many orders of magnitude, which gave far too wide or missing limits. Limits for ordinary fits can move by about 1e-6. Point estimates, bootstrap intervals and the closed-form two-component intervals are unchanged (refs #2137).

* `Xcoef_fixed` now stops when a name matches more than one fixed-effect column, for example when level `y` of factor `f` and a numeric predictor `fy` both expand to `fy`. The error names the repeated column and asks you to rename one variable. Before, the zero went to the first matching column and the other stayed free, without a message. Calls whose names each match one column are unchanged (refs #2136).

* `tidy(conf.int = TRUE)` with `effects = "cutpoint"` or `"ran_pars"` now returns `conf.low` and `conf.high` columns filled with `NA` and warns that no interval is available. The request used to be ignored without a message. The estimates, and `effects = "fixed"`, are unchanged (refs #2135).

* **Changed return value:** Wald intervals for communality, from `extract_communality(ci = TRUE, method = "wald")` and `confint(parm = "communality:...")`, no longer treat an unavailable link residual as zero. A trait whose residual is `NA`, for example one with Poisson and cloglog binomial rows in an `isdm_sources()` fit, now gets `NA` for the estimate and both limits. An unsupported link stops with the named error from `link_residual_per_trait()`. Before, the interval described a different quantity, often close to 1. `link_residual = "none"` and the phylogenetic tier are unchanged (refs #2134).

* **Changed return value:** a trait with no single link residual now gets `NA` for its variance, correlations and communality also when no trait in the fit has a non-zero residual, as in most `isdm_sources()` fits, where every trait has rows from two families. This applies to `extract_Sigma()`, `extract_Sigma_table()`, `extract_Omega()`, `extract_correlations()`, `extract_communality()`, `bootstrap_Sigma()`, `getResidualCov()`, `getResidualCor()`, the communalities in `summary()` and `gllvmTMB_diagnose()`, and the matching plots, all with the default `link_residual = "auto"`. Before, they warned that they return `NA` but returned the matrix without any link residual, while the Wald communality interval was `NA`. The same applies to a `student()` fit in which every trait has an estimated `df` of 2 or less, where the variance is not defined. For such fits, the default `plot(fit)` and `plot(fit, type = "correlation_ellipse")` draw the latent-scale correlations and say so in a message and in the subtitle. Standardised loadings stop with an error that names the alternative: this affects `plot_rotated_loadings()`, which draws them by default, and the `varimax_threshold` and `wald_retention` conventions of `suggest_lambda_constraint()`. Use `link_residual = "none"` for the latent-scale values, which are the numbers returned before. At the phylogenetic tier, communality intervals leave out the link residual, as before, so they can be finite where the point estimate is `NA`. The fit itself is unchanged (refs #2134).

* `predict(newdata = )` and `forecast_temporal()` now replace an `est` column that is already in `newdata` with the computed values, and say so in a message. Before, `out$est` returned the incoming column: `predict(type = "response")` even applied the inverse link to it, so passing one `predict()` result back as `newdata` gave wrong values without a message (refs #2132).

* `?simulate.gllvmTMB_multi` now says how right-censored `censored_poisson()` rows are simulated: each count is drawn from the uncensored Poisson and capped at the row's limit, so values below the limit are expected. The draws are unchanged (refs #1987).

* **Changed behaviour:** `confint(method = "bootstrap")` on fixed effects, and on a direct variance or dispersion parameter such as `sigma_eps`, now stops with an error of class `gllvmTMB_fixef_bootstrap_not_implemented`. It used to print a note, ignore `nsim` and `seed`, and return the Wald interval. Use `method = "wald"` or `method = "profile"` for these parameters. The bootstrap for covariance matrices, including `parm = "Sigma_unit"`, is unchanged (refs #2073).

* `simulate(fit, n = 2)` now stops with an error that says to use `nsim`, instead of R's "argument 2 matches multiple formal arguments" (refs #2046).

* `simulate()` now returns `NA` on rows whose response was missing and masked under `missing = miss_control(response = "include")`, as `residuals()` already does. It used to draw a value there. Draws on observed rows are unchanged for the same `seed`. `predictive_check()` now leaves those rows out of its density, grouped-statistic and rootogram plots; it used to count them as observed zeros (refs #1941).

* **Changed return value:** when the Hessian is not positive-definite (`pdHess = FALSE`), `summary()`, `vcov()` and `confint(method = "wald")` for fixed effects now give `NA` standard errors, covariances and limits with a warning, as `tidy()` already gave `NA`. They used to return finite numbers that are not reliable. Point estimates and `confint(method = "profile")` are unchanged (refs #2013).
* `getLV()`, `extract_ordination()` and `ordiplot()` now stop with a clear message when the only latent term in the fit is `spatial_latent()`. Such a fit has spatial fields on the mesh, not a score for each unit. The message points to `extract_Sigma(fit, level = "spatial")` for the cross-trait spatial covariance and to `fit$report$Lambda_spde` for the loadings. Before, the first two returned `NULL` and `ordiplot()` reported "Not enough latent axes". `getLoadings()`, `extract_loadings()`, `extract_latent_scores()` and `ordination_uncertainty()` use the same extractor and stop in the same way. Fits that also have an ordinary `latent()` term are unchanged (refs #1976).

* `gllvmTMBcontrol(REML = TRUE)` now stops with an error that says to pass `REML` to `gllvmTMB()`. It used to be ignored with a general warning about extra arguments, and the model was fitted by ML (refs #1910).

* **Estimates change for some wide formulas.** `traits(...) ~ env` and `traits(...) ~ env + latent(...)` now follow the usual R intercept rule and fit one intercept per trait, the same model as `~ 1 + env`. The same holds for `traits(...) ~ latent(...)`. Before, `~ env` fitted no intercepts and `~ latent(...)` alone fitted one intercept shared by all traits, without a warning, so estimates, log-likelihoods and AIC from such calls differ from earlier versions. Formulas that already start with `1` or `0` are unchanged, and `~ 0 + env`, `~ env - 1` and `~ +0 + env` still fit no trait intercepts. A main effect of a `column_data` field, such as `traits(...) ~ pathway`, now stops as rank-deficient because the trait intercepts already contain it: write `~ 0 + pathway` for one mean per pathway. A wide response-column coefficient formula whose basis has an intercept, such as `traits(...) ~ column_coef(1 + x | trait)`, used to fit one common intercept and now stops, because the trait intercepts duplicate the random ones: the long formula `value ~ 1 + column_coef(1 + x | trait)` fits the earlier model (refs #1757).
* `fit$report$eta` of an adaptive Gauss-Hermite (AGHQ) fit now includes each unit's latent contribution, so it equals the link-scale `predict(fit)` on the training rows. It used to hold only the fixed-effect part. Estimates, standard errors, log-likelihoods and `predict()` are unchanged. `fit$tmb_obj$report()$eta` still returns the fixed-effect part (refs #1925).

* `extract_Sigma()` and `extract_correlations()` on `engine = "julia"` fits now return `NA` only for the correlations of a trait whose variance is zero or not finite, as TMB fits do. Previously one such trait could make the whole correlation matrix `NA`. The covariances are unchanged (refs #1477).
* Fits that enter the AGHQ cap-1 stall recovery, including default binomial `latent()` fits sent there by `laplace_auto_refit`, now run faster. The recovery builds one tape that re-reads the quadrature points, instead of rebuilding the tape about `2 * length(par)` times for each gradient. The objective, the convergence rule and the estimates are unchanged (refs #2049).
* With `missing = miss_control(response = "include")`, `gllvmTMB()` now ignores a missing or infinite weight on a row whose response is `NA`, as the default `"drop"` mode already did. This holds for long and `traits()` data and for every family, including binomial, where `weights` are trial counts; `gllvmTMB_wide()` with binomial trial counts and `NA` responses no longer stops either. A non-finite weight on an observed response is still an error (refs #2051).

* `gllvmTMB()` now stops when every observed response has a weight of zero. Before, such a fit used no data but still reported convergence with an objective of 0. Fits in which only some weights are zero are unchanged (refs #1950).

* `gllvmTMB()` now stops when a model with a `latent()`, `indep()` or `dep()` term on the `unit` factor is given `unit` levels that have no rows in `data`. The error names the levels and suggests `droplevels()`. Before, each such level counted as a unit and appeared in `getLV()` and `ordiplot()` with a score of zero. Models without such a term, units whose responses are all `NA`, and fits with `engine = "julia"` are unchanged (refs #1952).

* `gllvmTMBcontrol(opt = ...)` now stops with an error that names `optArgs` and `optimizer`, instead of "argument 1 matches multiple formal arguments". Calls that worked before are unchanged (refs #1954).
* **Changed estimate:** for non-Gaussian traits, `getResidualCov()`, `getResidualCor()`, `extract_residual_cov()` and `extract_residual_cor()` now include the per-trait link residual on the diagonal (for example pi^2/3 for a binomial logit trait), as `extract_Sigma()` and `extract_correlations()` do by default. A binomial `latent(d = 1)` fit used to give a correlation matrix of all ones from these functions. Use `extract_Sigma(link_residual = "none")` for the latent-scale matrix. Gaussian fits are unchanged, and so are `extract_Sigma_B()`, `extract_Sigma_W()`, `summary()` and the `sd_global` and `sd_local` rows of `tidy()`, which stay on the latent scale (refs #1980).

* **Changed estimate:** for `ordinal_probit()` and `ordinal_logit()` traits, `predict(type = "response")` and `fitted()` now return the expected category on the 1 to K scale, computed from the fitted cutpoints, with or without `newdata`. They used to return `pnorm(eta)` or `plogis(eta)`, a number between 0 and 1 that is not a category quantity once K > 2. With `se.fit = TRUE` the standard error is the delta-method standard error of the expected category. `type = "link"` and `predict_missing()` are unchanged (refs #1949).
* `fit$fit_health$convergence_status` is now `"boundary"`, and `converged` is `FALSE`, when an estimated negative-binomial or beta-binomial dispersion, or an estimated Student-t `df`, has run to the ceiling that `check_gllvmTMB()` already warned about, and when a unit-level latent term has only one unit. An objective that underflowed to zero is `"degenerate"`. For `nbinom1()` both ends of the dispersion are flagged: the upper end, and a dispersion near zero, where NB1 becomes Poisson (see the entry on the Poisson limit above). `boundary_params` names the parameters. For fits with any status other than `"converged"`, `logLik()`, and so `AIC()`, `BIC()` and `deviance()`, now warns (class `gllvmTMB_logLik_not_converged`) and still returns the same value; rank selection with `select_lv()` does not repeat the warning for every candidate. When `anova()` tests fixed-effect zeros that the larger model releases, it now withholds the p-value for these newly flagged boundary fits, as it did for other boundary fits. Estimates and standard errors do not change (refs #1908, #1914, #1916, #1924).

* `predict()` and `fitted()` now honour `re.form` (the lme4 and glmmTMB spelling) as an alias of `re_form`, so `re.form = NA` returns population-level predictions. Previously it was ignored with a warning and the conditional predictions were returned. Supplying both spellings to `predict()` or `fitted()` is an error (refs #1911).

* `predict(newdata = )` now keeps the unit and species labels supplied in `newdata` when a level was not in the training data, instead of returning `NA` for them. A message counts the rows with an unseen or missing unit level and says they get population-level predictions (zero unit effect), and the unit tiers are reported as re-added only when at least one row matches a training unit. A column that contains an unseen level is returned as character. The predicted values are unchanged (refs #1946).

* `predict(newdata = )` on a fit with `phylo_latent(..., unique = TRUE)` now adds the shared phylogenetic effect and the per-trait phylogenetic effect one after the other, as the model does, instead of as one pre-summed term. Predictions on the training rows agree with `predict(fit)` to within floating-point rounding, as before; they change only at that level, near 1e-16 (refs #1138).

* `predict(newdata = )` now re-adds the unit-level diagonal random-regression tier (`diag_B_slope`, the per-trait intercept and slope deviations of `unique(1 + x | unit)` and of the default `latent(1 + x | unit, d = K)`) instead of omitting it with a warning. With the shared `rr_B_slope` tier below, a default `latent(1 + x | unit, d = K)` fit now reproduces its fitted linear predictor on training rows to within floating-point rounding. A row whose slope covariate is missing is `NA`, and a row whose unit was not in the training data gets no contribution from the tier; if `newdata` lacks the slope column the tier is still named in the warning (refs #1138).

* `predict(newdata = )` now re-adds the unit-level latent random-regression tier (`rr_B_slope`, from `latent(1 + x | unit, d = K)`) instead of omitting it with a warning. On training rows of a fit with `unique = FALSE` it reproduces the fitted linear predictor to within floating-point rounding. A row whose slope covariate is missing is `NA`, and a row whose unit was not in the training data gets no contribution from the tier; if `newdata` lacks the slope column the tier is still named in the warning (refs #1138).
* Refusal messages for temporal models in `gllvmTMB()` and in `predict(newdata = )` now name the keyword you wrote (`temporal_indep()`, `temporal_dep()` or `temporal_latent()`) instead of always `temporal_latent()` (refs #1921, #1922).

* A long formula written the wrong way round, such as `0 + trait ~ x`, now stops with an error that says to put the response column on the left of `~`, in `gllvmTMB()` and `screen_gllvmTMB()`. It used to report "All response rows are missing" (refs #2001).

* A namespace-qualified covariance keyword on the formula RHS (for example `gllvmTMB::phylo_latent(...)`) now stops with a message to write the unqualified keyword instead of failing with an opaque `the condition has length > 1` parser error (refs #2056).

* `select_lv(ranks = )`, `gllvmTMB(rank_candidates = )` and `d = "auto"` with structured sources now warn once when an information criterion could not compare every candidate. The warning names the candidates left out and why, and says that the choice is among the remaining candidates only, or that no rank was chosen. Before, the choice was only marked `provisional`, or missing, in the result. The warning also says when the reason is the automatic quadrature refit of `gllvmTMB()`, which is common with binary responses. The chosen ranks and the returned values are unchanged.

* `gllvmTMB(missing = "include")` now stops with a message pointing to `miss_control(response = "include")` instead of "$ operator is invalid for atomic vectors". `missing = NULL` still means the default (refs #1912).

* `gllvmTMB()` now names the wrong argument when a covariance keyword or a family is passed by position after the formula, for example "`unit_obs` must be a single column name", instead of failing with an opaque coercion error (refs #1906).

* `weights = wt` now works in `gllvmTMB()` (long and `traits()` data), `screen_gllvmTMB()` and `ridge_path()` when `wt` is a column of `data`, as in `glmmTMB()`. The expression is evaluated in `data` first, so a column now takes precedence over a variable of the same name in the calling environment (refs #1920, #1940).
* **Changed return value:** `fitted()` on a native `gllvmTMB()` fit now returns a numeric vector of fitted values in training-data row order, as `stats::fitted()` methods usually do, instead of a data frame. `fitted(fit)$est` no longer works: use `fitted(fit)`, or `predict(fit)` for the table with row identifiers. With `se.fit = TRUE` the standard errors are in the `"se.fit"` attribute. The fitted values and `predict()` are unchanged (refs #1919).

* `getLoadings(rotate = "none")` now prints its rotation hint once per dataset, loading shape and level in an R session, instead of on every call. A second model on the same data with the same loading shape does not repeat the hint, even if its predictors differ. The loadings are unchanged (refs #1953).

* `?gllvmTMBcontrol` now says which gradient `aghq_grad_tol` and `aghq_grad_tol_rel` check: the one with the quadrature points held fixed in the ordinary adaptation loop, and the full AGHQ objective's gradient after a cap-1 stall recovery or in the direct solver. Fits are unchanged (refs #1776).

* Help for `extract_Sigma()`, `extract_repeatability()`, `bootstrap_Sigma()` and `extract_residual_split()` now uses the scale names of de Villemereuil et al. (2016). `link_residual = "none"` gives latent-scale summaries. `link_residual = "auto"` gives liability-scale summaries for binomial, ordinal and multinomial traits; for Poisson, negative binomial, Gamma, Tweedie and Beta traits it adds a distribution-specific variance approximation. No number changes (refs #1276).

* `pedigree_to_A()` and `pedigree_to_Ainv_sparse()` now name how to build a
  valid three-column pedigree when the input is too narrow, and duplicate-ID
  refusals from `pedigree_to_A()` name how to fix the table (refs #1247).

* `gllvmTMB_check_consistency()` now checks whether the template can simulate
  before it checks `n_sim`. The template currently cannot, so every fit gives
  the "simulation not available" error at once, instead of first asking for a
  larger `n_sim`. The `n_sim` error names a replicate count larger than the
  fit's number of fixed parameters, for when simulation is available
  (refs #1859, #1878).

* The note printed when the default between-unit Psi is skipped no longer names internal parameters (`theta_diag_B[t]`, `s_B`), and it names only the kind of trait that was skipped (for example "2 categorical-contrast traits") instead of listing binary, categorical-contrast and ordinal traits together. A fit that skips more than one kind keeps the combined wording. The warning for an explicit `indep()` on single-observation ordinal traits also drops the internal names. Which traits get a between-unit Psi is unchanged (refs #1580).
* `engine = "julia"` can now fit NB1 (`nbinom1()`) and per-trait ordinal
  (`ordinal_logit()`, `ordinal_probit()`) models with fixed-effect covariates,
  as point fits only. This is opt-in through
  `control = gllvmTMBcontrol(julia_bridge = TRUE)`. The default is `FALSE`, so
  existing calls still refuse these fits. In one simulated data set per family,
  the ordinal log-likelihoods and slopes matched the native TMB fit. The NB1
  log-likelihood was 0.23 lower than the TMB fit, with one trait's dispersion
  at the Poisson limit in Julia. Confidence intervals for these fits, and
  binomial probit or cloglog models with covariates, remain unavailable on the
  Julia engine (refs #488, #1842).
* Right-censored `censored_poisson()` rows stay finite when the linear predictor is very negative. The log probability used to underflow there, and the objective and its gradient became `NaN`. Results at ordinary means and for uncensored rows are unchanged (refs #1748).

* `censored_poisson()` now stops when a right-censoring limit is not a finite whole number. A fractional limit such as 2.5 was accepted before, although it is not a possible count. Use the next whole number up instead (refs #1748).

* `compare_loadings()` now reports `NA`, infinite or zero-column loadings with
  its own messages, and still accepts logical matrices. For communality
  intervals, `extract_communality()` does the same for an `NA` confidence level
  and `confint()` for an `NA` or infinite bootstrap `nsim` (refs #2099).

* The message for unavailable Wald intervals on a total covariance from
  `confint()` now names `dep()` or `latent()` according to that tier's own term,
  and suggests `profile_ci_total_variance()` only when the tier has a
  unique-variance part (refs #2014).

* Printing a column subset of an `anova()` table now shows the columns that were
  kept instead of failing, and says when the row notes on its p-values were
  dropped (refs #2012).

* `simulate()` now warns when it receives an argument it does not use, such as
  `family =`, instead of ignoring it silently. The extra argument is not
  evaluated and the draws are unchanged (refs #2004).

* `predict(newdata = )` and `simulate(newdata = )` now use the fitted random
  effects when some or all of the unit-level or within-unit diagonal effects
  are fixed, as for single-trial binomial traits. Before, the values were `NA`
  when every trait was of that kind. In a mixed-family fit with only some such
  traits they were wrong for every trait, sometimes with no warning. Please rerun
  any `newdata` predictions or simulations from such fits. If the fitted
  effects cannot be read, both functions now stop instead of using zeros
  (refs #1982).

* Fixed-effect calls written with a namespace, such as `splines::ns(x, 2)` or
  `stats::poly(x, 2)`, no longer stop with "the condition has length > 1".
  Unsupported helpers written that way, such as `mgcv::s()` and
  `survival::strata()`, are refused by name (refs #1966).

* `link_residual_per_trait()` now stops with a named error when a trait uses an unsupported binomial link or a Poisson/Beta family off the log/logit links that define link-residual variance. Supported pairs are unchanged numerically; only the former `NA` or silent logit/log fallback now errors (refs #1864).

* `gllvm_julia_setup()` now starts Julia in one resolved Julia environment
  that holds GLLVModels.jl, RCall and Suppressor. Unless `julia_project`
  names one, it builds the environment once per checkout and Julia version
  under `tools::R_user_dir("gllvmTMB", "cache")`, which needs `julia` on
  `PATH` or `julia_home`; relying only on JuliaCall to find Julia is now an
  error. A build that failed is retried at the next setup. Before, Julia
  started in the default environment and could fail to precompile shared
  dependencies (for example `UndefVarError: laplacecdf`). On Linux, setup now checks
  before Julia starts that Julia's own `libunwind` is preloaded. Without
  the preload R can crash with a segmentation fault, so setup stops and
  prints the `export LD_PRELOAD=...` line to run before starting R.
  `options(gllvmTMB.julia_check_libunwind = FALSE)` skips this check.
  On Linux, Julia processes that R starts for this setup no longer see library
  folders from `LD_LIBRARY_PATH` that hold a system `libzstd`; with Julia 1.13
  the build could otherwise fail to unpack the package registry. If the build
  fails, the error shows the output from the first Julia error and the path of
  a log file with all of it (refs #2159).

* `gllvm_julia_fit()` now refuses a Gaussian fit when `mask` has any `FALSE`
  cell, as `gllvmTMB(engine = "julia")` already did. The Julia bridge fixes
  each trait intercept at its observed mean instead of estimating it jointly,
  so the result was not the maximum-likelihood fit. Use `engine = "tmb"` for
  Gaussian data with missing responses. All-`TRUE` masks and masks for other
  families work as before (#488).

* `aghq_psi_profile()` shows the likelihood cost of fixing one trait's
  unique variance in a complete unpenalised rank-one Poisson AGHQ fit.
  Direct integration checked the profiles on three simulated panels.
  The diagnostic reports likelihood differences without confidence intervals.


* A Gaussian `spatial_indep()` fit whose range and field scales never left their
  starting values, with a likelihood equal to the model without a spatial field,
  now reports `convergence_status = "not_converged"`. `check_gllvmTMB()` adds a
  failing `spatial_no_field_plateau` row. Estimates and the log-likelihood do not
  change. The check covers unweighted ML fits with an identity link in which the
  spatial field, with separate or shared (`common = TRUE`) trait variances, is
  the only random effect. It does not detect a poor fit whose spatial scales did
  move.

* Explicit AGHQ node counts now support a single ordinary rank-one
  `latent(..., unique = TRUE)` block in complete Poisson log-link panels
  with at least three traits, unit weights, and unconstrained parameters.
  Nested quadrature estimates shared loadings and trait-specific variances.
  Direct integration checks the likelihood on a small example. Standard
  errors and intervals are unavailable for this experimental point fit.

* Documented a known limitation for `ordinal_probit()` and `ordinal_logit()`: with integer-coded responses, when the highest ordinal category has no observations, K is taken from the largest observed code and no fit-time warning is given (unlike empty intermediate categories). Supply a factor with all its levels to get the warning, and merge unused top categories before fitting (refs #1397).

* `check_gllvmTMB()` and `fit$fit_health` now flag an ordinal fit in which two adjacent cutpoints coincide, for example because an intermediate category was never observed. The flag, `boundary_ordinal_cutpoint`, is raised when a cutpoint log-increment falls below `log(sd_thresh)` (about -9.2), and it also covers the `mi()` cumulative-logit cutpoints. Such fits used to pass every check with an increment standard error near 9500. They now have `fit_health$convergence_status = "boundary"` and `converged = FALSE`, and the `boundary_flags` row shows WARN. Flagged fits are no longer eligible for the automatic warm restart, so estimates can differ slightly when the first optimiser run stopped with a gradient of 0.01 or more. An unobserved top category of an integer-coded response is still not detected (refs #1397).

* `fit$fit_health$pd_hessian`, `sanity_multi()` and `check_gllvmTMB()` no longer report a positive-definite Hessian when TMB returns `pdHess = TRUE` but every fixed-effect variance is non-finite. They now agree with `vcov()` and `confint()`, which already refuse such a fit. These fits are also no longer eligible for the automatic warm restart (refs #1903).

* `suggest_lambda_constraint(convention = "varimax_threshold")` and `"wald_retention"` (the default recommendation of `suggest_lambda_constraints()`) now warn when the suggested matrix leaves a trait with no estimated loading. Those conventions pin in the varimax frame, while `gllvmTMB()` holds loadings above the diagonal at 0, so a trait pinned at 0 on its own axis and left free only on a later axis got no shared loading at all, and the fit still reported `convergence = 0`. The warning names a column order that keeps every loading estimable when one exists. The returned matrix is unchanged. `confirmatory_lambda()` warns in the same case (refs #1585).

* The data-informed svd restart now also runs when `lambda_constraint` fixes some unit-level loadings. It fills only the free loadings, pinned values are unchanged, and it is kept only when it converges to a lower objective, so such fits can now reach a better optimum with different estimates (refs #1585).

* `indep(..., common = TRUE)` and `scalar()` on the `cluster` and `cluster2` slots now estimate one shared trait variance at that grouping. They were previously accepted and then fitted as one variance per trait, so existing fits of this form will give different estimates, a different log-likelihood and fewer degrees of freedom. `extract_Sigma()` returns the shared value on every diagonal entry. Default `indep()` at those slots still estimates a separate variance per trait, and multinomial traits still refuse `common = TRUE` there. For these pooled fits, `confint()` on `Sigma_cluster` or `Sigma_cluster2` returns `NA` for the Wald and profile bounds, because one parameter does not line up with the per-trait diagonal (refs #2083).

* `vcov(fit, corr = TRUE)` returns the correlation matrix of the fixed-effect estimates. The argument was previously ignored and the covariance matrix came back. The default is unchanged, and coefficients held fixed through `Xcoef_fixed` stay `NA`. Variational fits (`integration = "va"`) do not support `corr` and still return the covariance matrix (refs #1943).

# gllvmTMB 0.9.3

* `select_lv()` previews rank comparison across named covariance sources.
  The rank-selection guide shows the supported model and scoring combinations.
  An information-criterion choice from an incomplete grid is provisional.
  Blocked cross-validation requires a finite score for every candidate and fold
  before it selects a model (#2140).

* Adaptive Gauss–Hermite quadrature (AGHQ) uses a fully adapted gradient
  for eligible complete rank-two Bernoulli logit panels with unpenalised
  loadings. It warm-starts the latent mode solve within each optimiser
  run and retries from zero if the warm solve errors (#2139, #2148).
  The solver remains experimental. Reported Wald intervals use the
  package's existing curvature, and inference calibration remains partial.

* `gllvmTMB()` and `select_lv()` now accept crossed named kernels for Poisson,
  NB1, NB2 and beta-binomial responses with their default links. Each kernel is
  fixed and uses its own grouping column. Models need trait intercepts and ranks
  zero or one with trait-specific source variances. Poisson and NB2 accept three
  or more crossed kernels; NB1 and beta-binomial accept two. NB1, NB2 and
  beta-binomial rank selection needs complete responses. The rank-selection
  guide shows one simulated example for each family, so check your own fits and
  folds before relying on a selected rank.

* `select_lv()` and `gllvmTMB()` (through `rank_candidates`) take four new
  arguments for rank selection with named covariance sources:
  `gaussian_restarts`, `count_restarts`, `nb1_restarts` and `site_groups`.
  The three restart arguments are off by default, so no comparison changes
  unless you turn one on. Each refits a candidate from extra starting values,
  using only the training groups of each fold: `gaussian_restarts` for two
  fixed kernels with Gaussian blocked cross-validation, `count_restarts` for
  masked repeated NB1 and zero-inflated NB2 blocked cross-validation, and
  `nb1_restarts` for masked NB1 with two named kernels. `site_groups` gives one
  site label per row, so `criterion = "bic_sites"` can count sites when the
  kernels are crossed; `select_lv()` refuses it elsewhere.

* `simulate(newdata = ...)` draws Poisson counts for ordinary latent
  Poisson fits and matches new-data traits by their fitted labels (#2031).

* The rank-selection article now has one table of the response families,
  covariance-source layouts and scores that the named-source `select_lv()`
  accepts in R and in the Julia package GLLVModels.jl, with each unavailable
  combination marked. It also states that the optional restarts
  (`gaussian_restarts`, `count_restarts`, `nb1_restarts`, `delta_restarts`) are
  off by default, that the default can pick a different rank from Julia on the
  shared count examples and can withhold a winner on simulated Gaussian data,
  and how far the second-mask comparisons reach. The table also records that R
  takes COM-Poisson blocked CV for two fixed kernels at one
  grouping. This table and the restarts change no default.

* The legacy `select_lv()` sweep flags ranks whose likelihood plateaus. Its
  table gains `logLik_gain`, the increase in `logLik` over the best smaller
  rank that fitted (`Inf` for the smallest rank; negative when the higher rank
  fitted worse), and `rank_saturated`, `TRUE` only when a higher rank's
  `logLik` is within numerical precision of that best smaller-rank value, so
  the extra axis adds no empirical support. A higher rank that fits clearly
  worse is not flagged. A saturated rank also raises a new default-on warning
  of class `gllvmTMB_select_lv_rank_saturated`. Saved results created before this
  diagnostic can still be printed (refs #1989).

* `select_lv()` and `gllvmTMB()` gain `delta_restarts = TRUE`, an optional
  training-only restart for masked delta Gamma blocked-CV rank comparisons.
  It applies to the rank-one phylogenetic, rank-zero ordinary candidate: the
  default fit competes with two fits started from the lower-rank training
  fits, and a restart replaces it only if the training log likelihood rises by
  more than 1e-8. Every attempt is listed in `restart_attempts`. The default is
  `FALSE` and leaves every score unchanged. The restarts use `nlminb`, so a
  `control` that sets another optimizer is refused, and the option cannot be
  combined with `count_restarts`, `nb1_restarts` or `gaussian_restarts`. On the
  recorded masked fixture the option makes the R and Julia selectors agree on
  both omission patterns (both select (0,0), largest fold-score gap 0.047).

* Wald intervals for phylogenetic signal include the shared phylogenetic
  variance in paired latent and diagonal models (#2118).
  `loading_profile()` references the fitted objective and reports an
  unavailable bound when the profile grid does not bracket it (#2119).

* Fit recorded cover proportions with `tab(delta)` or `zi_tab(delta)` in
  native TMB Laplace models. Both accept recorded zeros and ones and provide
  analytic conditional quantile residuals. `zi_tab()` estimates an extra-zero
  probability for each trait. That probability can be weakly identified when
  many zeros are expected under rounding alone. `zitab()` is a
  compatibility alias.

* `confint()` now offers parametric bootstrap percentile limits for direct Psi variances on complete-data exact-zero paired Gaussian fits. It preserves zero draws and reports failed refits. Coverage remains unverified.

# gllvmTMB 0.9.2

* Summaries of predictor-informed `latent(..., lv = ~ x)` fits show the
  fitted trait intercept beside the induced slopes or factor contrasts on the
  response link scale. The native engine and the R-to-Julia bridge use their
  existing fitted baselines. `extract_lv_effects()` keeps its existing output.

* `confint()` can profile one named Psi variance at a time on the exact paired Gaussian route. It returns the variance-scale limits and a status for each side. The chi-square reference cutoff has not been calibrated for boundary fits.

* `confint()` now provides pointwise Wald intervals for named-kernel covariance and Ψ targets on the exact paired Gaussian route. It withholds bounds for affected Ψ boundary targets and requires a positive-definite fitted Hessian. Interval coverage remains uncalibrated.

# gllvmTMB 0.9.1

* Fix the GCC 16 installation warning when TMB constructs three-dimensional
  arrays on x86-64 Linux.

# gllvmTMB 0.9.0

* An opt-in prior table now supports Normal and Student-t priors for supported
  coefficients, Gamma priors for supported natural-scale random-effect SDs,
  and LKJ priors for supported correlations. Named `unique_variance` targets
  can use Gamma priors on natural Psi SDs when the native TMB fit route admits
  them. Unsupported estimator and model combinations, including MSPL Psi
  priors, are refused explicitly.

* `phylo_*()` bar markers with an omitted `cluster`, as in `phylo_latent(0 + trait | taxon, tree = tree)` or `phylo_unique(1 + x | taxon, tree = tree)`, now group by the column on the right of the bar when it is in `data`, matching an explicit `cluster = "taxon"`. Previously the fit used a placeholder `species` column and checked the tree against that. A bar column missing from `data`, or `phylo_*()` terms that name different columns with `cluster` omitted, stop with a message naming the column or asking for one `cluster`. An explicit `cluster` is unchanged, and `kernel_*()` and `animal_*()` bar forms keep their existing behaviour (refs #1766).

* `estimator = "mspl"` fits with `binomial("cloglog")` no longer stop with "The LA-MSPL objective failed its penalty-off decomposition check" at low prevalence and many units. For a 0 response, the MSPL cloglog kernel held log(1 - p) constant once eta fell below log(1e-4), so the inner Laplace solve could not settle and the objective depended on where that solve started. It now uses log(1 - p) = -exp(eta) for every eta, which is the ML formula. Cloglog MSPL estimates shift wherever a 0 response has eta below log(1e-4): slightly in well-behaved fits, but possibly by a lot in degenerate fits with runaway loadings. Some fits that stopped with that error now return such a degenerate solution, usually with a warning. Logit and probit MSPL fits and all ML fits are unchanged (refs #1020).
* `simulate()` now stops when the stored per-row binomial trial-count vector length does not match the model rows, and `engine = "julia"` fits refuse a `N` matrix that is not traits x units. Correctly sized trial counts are unchanged (refs #1865).
* `known_sigma_eps = 0` is now admitted for a narrowly defined native TMB Gaussian model with exactly two named `kernel_latent(..., unique = TRUE)` tiers, one observation per unit-trait cell, trait-specific intercepts, unit weights, and unpenalized ML with Laplace integration. The likelihood uses the supplied kernels without a diagonal floor and omits the observation-error covariance exactly. One-kernel, Julia, non-Gaussian, predictor, offset, prior, penalty, and non-unit-weight variants remain unsupported. Initial fixed-seed fits show substantial component-recovery error, so this route is experimental; interval calibration and broad recovery are not established.

* `.eva_load_dll(rebuild = TRUE)` reuses an already-loaded EVA prototype DLL instead of unloading it while a live `MakeADFun` object still holds external pointers. Unloading had removed those pointers and could segfault the next evaluation (refs #1815).

* `animal_scalar(individual, pedigree = ped)` (and the other `animal_*` bare or `0 + trait | id` forms) now group by the column named in the keyword when `cluster` is omitted, matching an explicit `cluster = "individual"`. Previously the fit used a placeholder `species` column and checked the relatedness matrix against that. A missing named column, or two `animal_*` terms that name different grouping columns with `cluster` omitted, stop with a message naming that column or asking for one `cluster`. An explicit `cluster` is unchanged (refs #1765).
* `kernel_indep(K = K, unit = g)` (and the same named-`unit` order for `kernel_dep()`, `kernel_latent()`, `kernel_unique()`, and `kernel_scalar()`) now groups by `g` when `cluster` is omitted. The grouping used to be taken from the first argument by position, so this call treated `K` as the grouping column and stopped with a message about `K` rather than `g`. `kernel_indep(unit, K = K)` is unchanged, and an explicit `cluster` is unchanged (refs #1805).
* `family = "gaussian"` with `temporal_latent()` now builds the same family object as `family = gaussian()`. The temporal gate read `family$family` before character names were resolved, so the call stopped with `$ operator is invalid for atomic vectors`. Other single-name character families use that same lookup. `family = gaussian()` and `family = gaussian` are unchanged (refs #1804).

* On the TMB engine, two named Gaussian `kernel_latent(..., unique = TRUE)` terms can retain separate trait-specific diagonals when a known positive observation-error SD is supplied through `known_sigma_eps`, observation weights are positive, and the observed same-trait kernel patterns pass a separation check. Mixed-family and Julia-engine requests are not admitted. Unsupported requests now stop rather than silently dropping a diagonal. This check does not guarantee precise component estimates: known-truth investigations have shown poor recovery in some settings, and interval calibration remains unvalidated. Unconditional simulation and simulation with new data are not yet supported for multiple named kernels; conditional prediction on new data is also unavailable.
* `temporal_indep()` and `temporal_dep()` parser refusals now name the keyword that was used. The shared temporal parser had been hard-coded as `temporal_latent()`, so a two-trait `temporal_indep()` fit said `temporal_latent() requires at least three traits.` The three-trait rule itself is unchanged.

* `predict(newdata = )` now stops when the fitted `cluster2` column is absent and a `diag_cluster2` random effect would be re-added. It used to return the fixed-effects-only prediction without naming the omission. `re_form = ~0` still returns that fixed-effects prediction (#1788).

* `predict(newdata = )` now stops when the fitted species column is absent and phylogenetic random effects (`phylo_rr` / `phylo_diag`) would be re-added. It used to return the fixed-effects-only prediction while reporting that those random effects had been re-added. `re_form = ~0` still returns that fixed-effects prediction, and an unseen level of a species column that is present is unchanged (#1787).

* `getLoadings()`, `getLV()`, `getResidualCov()` and `getResidualCor()` still return the gllvmTMB result after `library(gllvm)`. `gllvm` exports S3 generics of those names, so attaching it was masking gllvmTMB's functions and the call failed with "no applicable method" on a `gllvmTMB` fit (#1759). The exported functions are unchanged: same arguments, and the same matrix or score list from `gllvmTMB::getLoadings()` and `gllvmTMB::getLV()`. Pass the fit as the first argument. A fit from `gllvm` is still handled by `gllvm`. This does not translate a `gllvm` object into a gllvmTMB result, and `getResidualCov()` on a gllvmTMB fit remains the trait covariance matrix rather than `gllvm`'s residual-covariance list.
* `simulate()` on a `gllvmTMB` fit still uses `simulate.gllvmTMB_multi()` after `library(gllvm)`. Attaching `gllvm` masks `stats::simulate()` with its own generic, which had no method for `gllvmTMB` fits (#1768). Pass the fit as the first argument. A fit from `gllvm` is still handled by `gllvm`.
* `y ~ 0 + trait` now stops with a message naming the factor when that factor has only one level, instead of `contrasts can be applied only to factors with 2 or more levels`. The same data with `y ~ 1` still fits. A trait with two or more levels is unchanged (#1783). `screen_gllvmTMB()` records the same classed warning and flags the fixed-effect design without aborting the screen.

* `predict(newdata = )` now stops when the fitted unit column is absent and unit-level random effects would be re-added. It used to return the fixed-effects-only prediction while reporting that those random effects had been re-added. `re_form = ~0` still returns that fixed-effects prediction, and an unseen level of a unit column that is present is unchanged (#1782).
* An uncalled family constructor (`family = gaussian`, the function) is now called once at the start of `gllvmTMB()`, before the wide/traits rewrite and before the `temporal_latent()` and response-column-coefficient gates. It used to stop in the multinomial-expansion scan with `cannot coerce type 'closure' to vector of type 'character'`, or later with `object of type 'closure' is not subsettable` on `temporal_latent()`, or with a Gaussian-only refusal on `column_coef()`. `family = gaussian()` is unchanged. `family = "gaussian"` still fits on paths that already accepted a character family. An uncalled `multinomial` is still expanded before the fit. A constructor that cannot be called with its defaults stops with a message asking for `gaussian()` or a character name (#1781).

* The latent-rank documentation regression scan (`test-latent-d-identifiable-range-doc.R`) still checks `vignettes/gllvmTMB.Rmd` under `R CMD check` (that file is in the built tarball) and fails if it is missing. The two pkgdown article sources under `vignettes/articles/` skip with a clear message when they are absent (`.Rbuildignore` excludes that directory from the tarball). The article scan still runs in a source checkout. No assertion was relaxed (#1770).
* An AGHQ fit whose adaptation loop stalls at cap 1, where every backtracked step of the frozen-node surrogate raises the honest AGHQ objective, now tries to descend that objective before giving up (#1746). The surrogate's gradient leaves out how the adaptation point moves with the parameters. So the measured gap to the honest gradient, a central finite difference of the re-adapted objective, is added to the surrogate. A step is kept only if it lowers the honest objective. The fit is reported `converged` only if the honest gradient meets the unchanged `aghq_grad_tol` / `aghq_grad_tol_rel`. Otherwise it is still reported as stalled, now with the honest gradient. Tolerances, the acceptance rule and the multi-start ranking are unchanged. On the binomial runaway cell used by the runaway-warning tests, the default Laplace auto-refit had converged or stalled depending on round-off: it converged at the usual optimisation level and stalled under the coverage build. It now converges in both, at a point 1.7e-4 lower on the penalised objective, with parameters within 0.006 of the previous fit. Recovery after a cap-1 stall can add up to three capped inner-optimiser runs, each with one central-difference true-gradient evaluation, plus backtracking honest-objective evaluations.
* `kernel_indep(unit, K = K)` and `kernel_latent(unit, K = K)` now fit when `cluster` is omitted. The grouping column named in the kernel term is used, which is the one-grouping layout in the keyword-grid article. The same rule applies to one bare `kernel_dep()`, `kernel_unique()`, or `kernel_scalar()` term. Previously the fit built a placeholder `species` column and checked `K` against it, and the error named `phylo_vcv` and told you to supply a tree. A `K` that still does not match that grouping names `K` and the grouping column. An explicit `cluster` is unchanged, including the replicated `kernel_latent()` example (`unit = "obs"`, `cluster = "site"`). Two kernel terms that name different grouping columns, with `cluster` omitted, still stop and ask for one `cluster`. Phylogenetic `phylo_*()` checks are unchanged (#1752).

* `latent(..., d = )` now refuses logical values, negative ranks, missing values, vector ranks, and rank symbols or expressions that evaluate to those values, using the same parser message as fractional literals (`d = 0`, `d = 2.9`). Valid whole-number ranks, including variables such as `k <- 2` in the formula environment, are unchanged (#1750).
* `phylo_latent()`, `animal_latent()`, `kernel_latent()` and `spatial_latent()` apply the same `d` validation during formula desugar (including augmented `phylo_latent()` bars), reusing the #1750 helper (#1762).
* `make_mesh()` now stops with a dedicated error when some coordinates fall outside the mesh triangulation (for example because `cutoff` is too large), naming how many locations are outside and suggesting a smaller `cutoff` or a larger mesh extent. Hand-assembly hints for malformed `A_st` objects are unchanged (#1753).
* `gllvmTMB()` now refuses `Inf` and `-Inf` in the observed response or in fixed-effect predictors before optimisation, naming the response or design column and giving a next step, instead of failing inside `nlminb`/`TMB` with `NA/NaN/Inf in 'y'` or `foreign function call`. Missing (`NA`) responses are still dropped; `NaN` responses are still treated as missing; the existing `NA in the fixed-effect design matrix` and finite-`weights` checks are unchanged (#1751).
* An estimated Tweedie power stays inside about 1.000006 and 1.999994. The stored parameter is mapped smoothly onto that interval, so the fit can still move and the gradient does not drop to zero. TMB's density does not match the tweedie package, and then becomes non-finite, once the power gets closer to 1 or 2. A free fit that finishes within 1e-5 of either end warns once (class `gllvmTMB_tweedie_p_boundary`) and names the estimate and that end. If the fitted dispersion is below 0.1, that warning also says TMB's Tweedie density accuracy degrades there. A power fixed with `tweedie(p = ...)` inside that same interval is stored on the same map and comes back unchanged. A fixed power outside the interval, and still strictly between 1 and 2, is kept at the nearer end. The fit warns once (class `gllvmTMB_tweedie_p_clamp`) with the requested power, the power used, and those two ends. Laplace, MSPL and the variational engine use that fixed value. Powers of 1 or below, or of 2 or above, are still refused. In: estimated and fixed powers on the Laplace, MSPL-weight, and variational paths, for dispersion at least 0.1 on the checked grid of means and responses. Partial: dispersion below 0.1, where the series inside TMB's density is truncated and the boundary warning says so (#1365).
* `logit_p_tweedie` is no longer a logit. A saved value of that parameter, a profile or confidence interval built from it, or a `start_from` fit from before this change is read on the smooth power map and is not the old power `1 + plogis(theta)`.

* **Default change (#1389, maintainer decision 31 Oct 2026): `gllvmTMB()` now attempts an AGHQ refit automatically when the Laplace-accuracy audit fires.** When the Laplace logLik is more than `laplace_warn_thresh` (default 2) units above the marginal likelihood at the fitted parameters, the model is refitted with 9-node adaptive Gauss-Hermite quadrature (`aghq = 9`). The AGHQ fit is returned only if the refit uses AGHQ and converges; otherwise the Laplace fit is retained. A successful returned refit records provenance in `fit$laplace_auto_refit`. This knowingly reverses the 2026-07-28 decision that AGHQ ships opt-in: an eligible flagged Laplace fit now triggers a refit attempt. The audit's scope is unchanged (Laplace fits whose only random block is the between-unit latent block, `d` 1 to 3, within the work cap), so most fits are unaffected. The refit takes the `aghq = 9` defaults, including the default loading ridge (`tau = 2`), so `logLik()` on it carries the existing penalised-fit warning. **The refit keeps the loading ridge on purpose** (an explicit ridge, `aghq_ridge` or `loading_ridge`, is the documented way to opt out of the refit; the refit itself uses the `aghq = 9` default). `getLoadings()`, `getLV()`, `extract_ordination()`, `extract_loadings()`, `rotate_loadings()` and `ordiplot()` work on the returned fit: it now stores the conditional modes of the unit scores (`fit$aghq$z_B_mode`) and they are read from there, so the scores are modes at the AGHQ-estimated parameters, not quadrature posterior means. Score uncertainty (`ordination_uncertainty()`, `getLV(se = TRUE)`, `ordiplot(ellipse = TRUE)`) is not available on an AGHQ fit and now says so with a classed error; use `laplace_auto_refit = FALSE` for it. Conditional `fitted()`, `predict()`, `residuals()` and `simulate()` use fitted latent modes; they do not average over latent-score uncertainty. To keep the plain Laplace fit, pass `gllvmTMBcontrol(laplace_auto_refit = FALSE)` (the warning is then given as before). The refit is also skipped when `aghq`, `aghq_ridge` or `loading_ridge` is set explicitly, `optimizer_passes > 1`, `warn_runaway = FALSE` or `laplace_warn_thresh = FALSE`; if the AGHQ refit fails or does not converge, the Laplace fit is returned with a message. Bootstrap refits never auto-refit, so replicates keep the estimator of the fit they resample.
* `gllvmTMB()` now warns at fit time when the Laplace logLik is more than 2 units above the marginal likelihood it approximates, as on a probit two-factor fit that was 67 units too high with every other check passing. It runs the `laplace_accuracy` audit of `check_gllvmTMB()` (same scope: Laplace fits with a between-unit latent block of `d` 1 to 3, same work cap) at the end of the fit. The threshold is `gllvmTMBcontrol(laplace_warn_thresh = 2)`; `FALSE` or `warn_runaway = FALSE` turns it off (#1389).
* `Beta()` fits now stop when an observed response lies within 1e-12 of 0 or 1 (for example `y = 1e-16`), not only at exactly 0 or 1, and the error names the offending rows of `data` (class `gllvmTMB_response_support`). Such values were silently clamped to `[1e-12, 1 - 1e-12]` inside the likelihood. Part of #1485: the clamp itself in the TMB template remains.
* A phylo keyword `vcv =` that disagrees with the global `phylo_vcv =` now stops with class `gllvmTMB_phylo_vcv_conflict` instead of dropping the in-keyword matrix when the dimensions match (#1372).
* The default between-unit Psi of `latent(unique = TRUE)` is now kept for a single-trial binary trait whenever some (trait, unit) cell has more than one 0/1 row, as it already was for replicated ordinal traits. Replicated Bernoulli rows identify a per-unit variance. Psi is still skipped when every cell has one row. The skip note now states that condition and no longer points to `indep()`, which cannot be combined with `latent()` (#1591).
* `confirmatory_lambda()` no longer applies `+1` anchors by default (`anchors = NA`, zeros only). A `+1` anchor is an extra restriction on unit-variance latent axes, not a scale choice; anchors, including `anchors = NULL` auto-picking, are now an explicit opt-in. The `pin_top_one` convention of `suggest_lambda_constraint()` is documented the same way. `check_gllvmTMB()` no longer reports `near_zero_B_loading` / `near_zero_W_loading` for a diagonal loading fixed by `lambda_constraint`. Part of #1585: varimax-frame pins from `suggest_lambda_constraint()` and the svd restart under a mapped `theta_rr_B` remain open.
* `predict(newdata = )` on a fit with a shared phylogenetic term of rank two or more (`phylo_latent(d = 2)`, `phylo_dep()`) now returns exactly `predict(fit)` on the training rows. The phylogenetic contribution was summed through a matrix product, so its last digit depended on the linear-algebra library R was built with (differences near 1e-16). It is now summed one latent axis at a time, as the model does (part of #1138).
* `predict(newdata = )` now re-adds the `cluster2` diagonal tier (`diag_cluster2`), so `predict(fit, newdata = <training rows>)` equals `predict(fit)` exactly on a fit carrying it, instead of omitting it with a warning. The tiers still omitted (`equalto`, the `*_slope` blocks, the phylogenetic and SPDE slope blocks, kernel) are still named in the warning (part of #1138).
* `extract_repeatability()` (Wald and bootstrap), `bootstrap_Sigma(what = "ICC")` and `extract_ICC_site()` now add the estimated Gaussian (or lognormal) observation residual `sigma_eps^2` to the within-unit variance. With replicate rows inside a `unit_obs` record the reported repeatability was `v_B / (v_B + v_W)` and left measurement error out of the denominator, which inflated it (0.54 / 0.62 / 0.75 against a true 0.3 on the issue's data). Fits with one row per record fix `sigma_eps` near zero and are unchanged (#1569).
* The refusal for a slope-only term over a grouping column (`indep(0 + x | species)`, `latent(0 + x | species)`, a bare `(0 + x | species)`) no longer says to fit one covariate per term. It now names the route that fits, `animal_slope(x | species, A = A)` or `phylo_slope(x | species, tree = tree)` on a copy of the trait column, and the keyword-grid article documents that idiom (#1161). Phylogeny on the trait covariance `Sigma` is a separate, still open piece.
* `predict(newdata = )` now re-adds a slope-only phylogenetic or pedigree random slope, `phylo_slope(x | species, tree = tree)` or `animal_slope(x | species, A = A)`, so `predict(fit, newdata = <training rows>)` equals `predict(fit)` exactly on such a fit instead of omitting the slope with a warning. `newdata` needs the grouping column and the covariate; a group level the fit never saw gets the fixed-effects prediction. Phylogenetic terms with both an intercept and a slope (for example `phylo_indep(1 + x | species)`) and slopes grouped on the trait column (`phylo_slope(x | trait)`) are not re-added yet and are still named in the warning (part of #1138).
* `compare_loadings()` now matches rows by trait name when both matrices have row names (reordering `Lambda_a` to `Lambda_b`) and stops when the two row-name sets differ; unnamed input is still matched by position. `ridge_path()` sorts `tau` before refitting, so its rows and printed table run from the strongest penalty to the weakest, and no longer repeats the `extract_communality()` note once per `tau` (#1590).
* The once-per-session note for a species-level phylogenetic term plus `indep(0 + trait | species)` at `unit != species` no longer names `phylo_indep(species)` when you wrote `phylo_latent(..., unique = TRUE)`, no longer recommends `indep()` to a call that already uses it, and no longer prints internal slot names (`q_sp`, `p_it + q_it`). With the `unit != cluster` refusal (#1645) and the alt-refit warning rewording (#1679), this completes #1572.
* `predict(newdata = )` now re-adds the spatial intercept and slope fields of `spatial_unique(1 + x | coords)` (the `spde_slope` tier), so on training rows it reproduces the fitted linear predictor exactly instead of omitting the tier with a warning. New rows use their own coordinates and their own value of `x`; a row with a missing `x` gets `NA`. If `newdata` lacks `x` or the coordinate columns, the tier is still named in the warning, and coordinates outside the mesh are reported as they are for the other spatial fields. Not covered by this entry, and still named in the warning: `spatial_dep(1 + x | coords)` and `spatial_indep(1 + x | coords)` slopes, and the reduced-rank part of `spatial_latent(1 + x | coords)` (refs #1138).
* `extract_coevolution_modules()` now standardises the within-lineage blocks by the total covariance (shared plus the per-trait `Psi` diagonal) instead of the shared part alone. Standardising by the shared blocks gave singular values of exactly 1 whenever `d` was at most the number of traits per lineage. The singular values are now below 1 for a tier whose `Psi` is estimated above zero (for example `kernel_latent(..., unique = TRUE)`); a latent-only tier still returns 1 and the trait loadings are the informative output. The return documentation and the example say so (#1570).
* `simulate()` now redraws the SPDE spatial fields of `spatial_indep()`, `spatial_scalar()` and `spatial_latent()` (including its unique companion) from the fitted precision, instead of reusing the fitted field. Simulate-based intervals on those fits no longer rest on a conditional draw that understates between-unit variability. Slope-augmented SPDE fits still fall back to conditional simulation with a warning; the `simulate()` and `bootstrap_Sigma()` documentation no longer lists `phylo_diag` as unredrawn, which it already was. Part of #750 (a coverage study on a structured-Sigma scenario is still open).
* `predict(newdata = )` now re-adds the reduced-rank spatial intercept and slope fields of `spatial_latent(1 + x | coords, d = K)` (the `spde_latent_slope` tier), so on training rows it reproduces the fitted linear predictor instead of omitting the tier with a warning. New rows use their own coordinates and their own value of `x`; a row with a missing `x` gets `NA`. If `newdata` lacks `x` or the coordinate columns, the tier is still named in the warning, and coordinates outside the mesh are reported as they are for the other spatial fields. Not covered by this entry, and still named in the warning: the trait-specific companion fields that `unique = TRUE` adds to the same term (refs #1138).
* `vcov()` on a fit with no standard errors no longer suggests `method = "profile"`, which it does not accept. `extract_Sigma(part = "shared")` and `part = "unique"` no longer print that a link residual was added when that residual is only applied to `part = "total"` (#1580).
* An explicit `indep()` or `diag()` on single-observation ordinal traits is mapped off, with a warning, under the same identifiability gate as the default between-unit Psi. One observation per (trait, unit) cannot separate that diagonal from the fixed threshold scale (#1574).
* `predict(newdata = )` now re-adds the per-trait spatial intercept and slope fields of `spatial_dep(1 + x | coords)` and `spatial_indep(1 + x | coords)` (the `spde_dep_slope` tier, together with the `spde_slope` switch it runs through), so on training rows it reproduces the fitted linear predictor exactly instead of omitting the tier with a warning. New rows use their own coordinates, their own trait and their own value of `x`; a row with a missing `x` gets `NA`. If `newdata` lacks `x` or the coordinate columns, the tier is still named in the warning, and coordinates outside the mesh are reported as they are for the other spatial fields. Not covered by this entry, and still named in the warning: `spatial_slope()` response-column slopes (refs #1138).
* Bootstrap wrappers keep `nsim = 500`. That default no longer warns that it is too small. The warning names `nsim`, and the `profile_ci_total_variance()` hint is shown only when the bootstrap asks for Sigma diagonals. `bootstrap_Sigma()` still warns when `n_boot` is below 999 (#1576).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` pass the stored phylogeny inside the generated `phylo_*()` keyword. The refit no longer prints the global `phylo_vcv` / `phylo_tree` deprecation (#1568).
* `engine = "julia"` now stops on `REML = TRUE`, a non-`NULL` `lambda_constraint` and a non-`NULL` `known_V` (class `gllvmTMB_julia_unsupported_arg`) instead of silently ignoring them (#1347).
* `engine = "julia"` now also stops on `cluster2`, `phylo_vcv`, `phylo_tree`, `mesh` and `missing = miss_control(predictor = "model")` (class `gllvmTMB_julia_unsupported_arg`), and on non-default `d_B`, `d_W`, `init_strategy`, `start_method`, `aghq` and `aghq_ridge` in `gllvmTMBcontrol()` (class `gllvmTMB_julia_unsupported_control`). These were accepted and never reached GLLVModels.jl (#1347).
* `offset()` now admits a nonzero offset on `binomial(cloglog)` rows (change of support, e.g. `log(area)`), not only on count families and not only inside an integrated `isdm_sources()` fit. `binomial(logit)` and `binomial(probit)` still refuse a nonzero offset (#946).
* `gllvmTMB_check_consistency()` now stops with a "simulation not available"
  error when the template cannot simulate new responses (it currently cannot),
  instead of returning `"information_matrix_singular"`, and stops with an error
  naming the parameter count when `n_sim` is not larger than it. Its help page
  now describes `$marginal_bias`, `$joint_p_value` and `estimate` as TMB
  defines them (#1582).
* `suggest_lambda_constraint()` and `suggest_lambda_constraints()` gain `unit_obs` to name the within-unit column on the formula path (default `"site_species"`, as in `gllvmTMB()`), and their no-term errors name the level as `"unit"` / `"unit_obs"` (#1587).
* `check_gllvmTMB()` no longer reports `boundary_flags` as `PASS` "none" while a `boundary_phi_*` dispersion-ceiling row is `WARN`: the summary row now turns `WARN` and names those rows. `print(fit)` also points to `gllvmTMB_diagnose(fit)` when the optimiser did not converge cleanly (#1351).
* `?compare_dep_vs_two_psi` and `?compare_indep_vs_two_psi` now say a flag means the two fits disagree, not that the paired model failed, and that the default `threshold = 0.10` is not calibrated (#1571).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` now return `lrt`, a one-row likelihood-ratio test of the paired fit against the refit (`chi2`, `df`, `p_value`, plus both log-likelihoods). The refit contains the paired fit for `dep`; for `indep` the paired fit is the larger model. `rel_disagreement` and `flag` are unchanged and remain descriptive. The chi-square reference is approximate at the boundary (#1571).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` now also return `boundary`, a list with `joint` and `alt` boundary flags for the paired fit and the refit, and print a note when either fit sits on a boundary: the likelihood-ratio `p_value` is unreliable there even when `pdHess` is `TRUE` (#1732).
* `loading_profile()` and `loading_ci(method = "profile")` now refit the model
  they profile: `unit_obs`, `REML` and `control` (including `loading_ridge`)
  are kept, so a `unit_obs`-tier profile no longer returns an all-`NA` curve and
  ridged and REML fits are profiled on their own objective. A valid call no
  longer warns once per loading or prints alias notices, failed refits are
  reported with the first error, and `level = "B"` / `"W"` are accepted as
  documented (#1584).
* `predict()` and `fitted()` no longer return the internal `species = "placeholder"` column on fits without a species/cluster grouping, nor the auto-generated `.family_wide_` column on wide mixed-family fits (#1406).

# gllvmTMB 0.8.0

* `y ~ 0 + trait` now stops with a message naming the factor when that factor has only one level, instead of `contrasts can be applied only to factors with 2 or more levels`. The same data with `y ~ 1` still fits. A trait with two or more levels is unchanged (#1783). `screen_gllvmTMB()` records the same classed warning and flags the fixed-effect design without aborting the screen.

* The get-started regression scans for issues #1327 and #1328 now read `README.md` and `vignettes/gllvmTMB.Rmd` through the shared package-source resolver, so they run under `R CMD check` instead of skipping when those files are only in `00_pkg_src`. No fitted model, likelihood, or reported number changes (#1778).

* Source scans of `src/`, `R/`, `man/`, and the shipped vignette now find those files when `R CMD check` runs the tests from `*.Rcheck/tests/testthat`, and they stop if a file is missing instead of skipping. No fitted model, likelihood, or reported number changes (#1770).

* The latent-rank documentation regression scan (`test-latent-d-identifiable-range-doc.R`) still checks `vignettes/gllvmTMB.Rmd` under `R CMD check` (that file is in the built tarball) and fails if it is missing. The two pkgdown article sources under `vignettes/articles/` skip with a clear message when they are absent (`.Rbuildignore` excludes that directory from the tarball). The article scan still runs in a source checkout. No assertion was relaxed (#1770).
* An AGHQ fit whose adaptation loop stalls at cap 1, where every backtracked step of the frozen-node surrogate raises the honest AGHQ objective, now tries to descend that objective before giving up (#1746). The surrogate's gradient leaves out how the adaptation point moves with the parameters. So the measured gap to the honest gradient, a central finite difference of the re-adapted objective, is added to the surrogate. A step is kept only if it lowers the honest objective. The fit is reported `converged` only if the honest gradient meets the unchanged `aghq_grad_tol` / `aghq_grad_tol_rel`. Otherwise it is still reported as stalled, now with the honest gradient. Tolerances, the acceptance rule and the multi-start ranking are unchanged. On the binomial runaway cell used by the runaway-warning tests, the default Laplace auto-refit had converged or stalled depending on round-off: it converged at the usual optimisation level and stalled under the coverage build. It now converges in both, at a point 1.7e-4 lower on the penalised objective, with parameters within 0.006 of the previous fit. Recovery after a cap-1 stall can add up to three capped inner-optimiser runs, each with one central-difference true-gradient evaluation, plus backtracking honest-objective evaluations.
* `latent(..., d = )` now refuses logical values, negative ranks, missing values, vector ranks, and rank symbols or expressions that evaluate to those values, using the same parser message as fractional literals (`d = 0`, `d = 2.9`). Valid whole-number ranks, including variables such as `k <- 2` in the formula environment, are unchanged (#1750).
* `phylo_latent()`, `animal_latent()`, `kernel_latent()` and `spatial_latent()` apply the same `d` validation during formula desugar (including augmented `phylo_latent()` bars), reusing the #1750 helper (#1762).
* `make_mesh()` now stops with a dedicated error when some coordinates fall outside the mesh triangulation (for example because `cutoff` is too large), naming how many locations are outside and suggesting a smaller `cutoff` or a larger mesh extent. Hand-assembly hints for malformed `A_st` objects are unchanged (#1753).
* An estimated Tweedie power stays inside about 1.000006 and 1.999994. The stored parameter is mapped smoothly onto that interval, so the fit can still move and the gradient does not drop to zero. TMB's density does not match the tweedie package, and then becomes non-finite, once the power gets closer to 1 or 2. A free fit that finishes within 1e-5 of either end warns once (class `gllvmTMB_tweedie_p_boundary`) and names the estimate and that end. If the fitted dispersion is below 0.1, that warning also says TMB's Tweedie density accuracy degrades there. A power fixed with `tweedie(p = ...)` inside that same interval is stored on the same map and comes back unchanged. A fixed power outside the interval, and still strictly between 1 and 2, is kept at the nearer end. The fit warns once (class `gllvmTMB_tweedie_p_clamp`) with the requested power, the power used, and those two ends. Laplace, MSPL and the variational engine use that fixed value. Powers of 1 or below, or of 2 or above, are still refused. In: estimated and fixed powers on the Laplace, MSPL-weight, and variational paths, for dispersion at least 0.1 on the checked grid of means and responses. Partial: dispersion below 0.1, where the series inside TMB's density is truncated and the boundary warning says so (#1365).
* `logit_p_tweedie` is no longer a logit. A saved value of that parameter, a profile or confidence interval built from it, or a `start_from` fit from before this change is read on the smooth power map and is not the old power `1 + plogis(theta)`.

* The extra `"svd"` start of a default `latent()` fit (#1331) no longer replaces the default start's fit when its lower objective comes with a runaway loading (largest per-trait loading at least 25 times the typical one) that the default fit does not have. On `psych::sat.act` (Gaussian, probit and ordinal-probit traits, `d = 2`) that restart reached an ordinal loading of 25.4 and a Laplace logLik 325 units above the quadrature value, so the returned fit had a logLik of -3831 instead of -4130. The restart history says why the restart was not selected (#1713).
* `extract_Sigma()` on a `kernel_latent()` tier without `unique = TRUE` now says the kernel tier is latent-only and suggests `kernel_latent(..., unique = TRUE)`; it used to suggest a `phylo_latent()` refit and mention a "phylo-equivalent engine path". `summary()` on a `latent(..., unique = FALSE)` fit prints its latent-only note once per call instead of three times, and the note no longer reads as if `unique = FALSE` were the default (#1580).

* `simulate_site_trait(seed =)` and `simulate_unit_trait(seed =)` restore the caller's random-number state on exit, including on error. A given seed still gives the same simulated data. Tests that draw from the global RNG after a seeded call must set their own seed (#1602).

* VA optimizer polishing retains an already qualified start when a nearly tied candidate fails the existing gradient health rule; the rejected candidate remains in the optimizer record. This does not change the health threshold or establish uncertainty calibration.

* Optional `gllvmTMBcontrol(fixed_effect_priors = ...)` adds normal priors to named fixed intercepts and slopes independently of `loading_ridge`. `fixed_effect_priors()` constructs explicit logit/probit latent-reference scales for already standardized predictors. No fixed-effect prior is added by default. Initial support is ordinary unit-tier `latent()`/`indep()` Gaussian or binomial logit/probit native Laplace models with complete observations. Eligible latent models can request AGHQ; the combined route has a rank-one probit reference check and its interval coverage is unvalidated. Ineligible AGHQ requests can fall back to Laplace with a warning; inspect `fit$aghq$used` and `fit$aghq$converged`. A non-converged AGHQ fit warns. `dep()`, structured sources and other estimators are rejected. Estimates are MAP points with local approximate posterior curvature; profile, bootstrap and prediction-SE intervals remain unavailable. See the worked binary-priors article.


* **Default change:** `gllvmTMBcontrol()` now defaults to `n_init = 3` (was 1). A default fit tries the default start, two jittered restarts and, when applicable, an SVD restart, and selects among eligible starts, so default fit time rises and some fits land on a better optimum than before. The extra starts are drawn under a fixed internal seed and do not touch the session random-number stream, so default fits are reproducible and leave `.Random.seed` unchanged. `n_init = 1L` removes the jittered restarts; also set `svd_start = FALSE` when applicable to use a single start. `engine = "julia"` still refuses only an explicit `n_init > 1` (#1331).
* The `sigma_eps` auto-suppress note no longer names `indep(0 + trait | ...)` when the per-row diagonal is the folded Psi of `latent(..., unique = TRUE)` or a legacy `unique()` term. It now names the grouping and those two forms generically (part of #1580).

* **Default change (#1389, maintainer decision 31 Oct 2026): `gllvmTMB()` now attempts an AGHQ refit automatically when the Laplace-accuracy audit fires.** When the Laplace logLik is more than `laplace_warn_thresh` (default 2) units above the marginal likelihood at the fitted parameters, the model is refitted with 9-node adaptive Gauss-Hermite quadrature (`aghq = 9`). The AGHQ fit is returned only if the refit uses AGHQ and converges; otherwise the Laplace fit is retained. A successful returned refit records provenance in `fit$laplace_auto_refit`. This knowingly reverses the 2026-07-28 decision that AGHQ ships opt-in: an eligible flagged Laplace fit now triggers a refit attempt. The audit's scope is unchanged (Laplace fits whose only random block is the between-unit latent block, `d` 1 to 3, within the work cap), so most fits are unaffected. The refit takes the `aghq = 9` defaults, including the default loading ridge (`tau = 2`), so `logLik()` on it carries the existing penalised-fit warning. **The refit keeps the loading ridge on purpose** (an explicit ridge, `aghq_ridge` or `loading_ridge`, is the documented way to opt out of the refit; the refit itself uses the `aghq = 9` default). `getLoadings()`, `getLV()`, `extract_ordination()`, `extract_loadings()`, `rotate_loadings()` and `ordiplot()` work on the returned fit: it now stores the conditional modes of the unit scores (`fit$aghq$z_B_mode`) and they are read from there, so the scores are modes at the AGHQ-estimated parameters, not quadrature posterior means. Score uncertainty (`ordination_uncertainty()`, `getLV(se = TRUE)`, `ordiplot(ellipse = TRUE)`) is not available on an AGHQ fit and now says so with a classed error; use `laplace_auto_refit = FALSE` for it. Conditional `fitted()`, `predict()`, `residuals()` and `simulate()` use fitted latent modes; they do not average over latent-score uncertainty. To keep the plain Laplace fit, pass `gllvmTMBcontrol(laplace_auto_refit = FALSE)` (the warning is then given as before). The refit is also skipped when `aghq`, `aghq_ridge` or `loading_ridge` is set explicitly, `optimizer_passes > 1`, `warn_runaway = FALSE` or `laplace_warn_thresh = FALSE`; if the AGHQ refit fails or does not converge, the Laplace fit is returned with a message. Bootstrap refits never auto-refit, so replicates keep the estimator of the fit they resample.
* `gllvmTMB()` now warns at fit time when the Laplace logLik is more than 2 units above the marginal likelihood it approximates, as on a probit two-factor fit that was 67 units too high with every other check passing. It runs the `laplace_accuracy` audit of `check_gllvmTMB()` (same scope: Laplace fits with a between-unit latent block of `d` 1 to 3, same work cap) at the end of the fit. The threshold is `gllvmTMBcontrol(laplace_warn_thresh = 2)`; `FALSE` or `warn_runaway = FALSE` turns it off (#1389).
* `Beta()` fits now stop when an observed response lies within 1e-12 of 0 or 1 (for example `y = 1e-16`), not only at exactly 0 or 1, and the error names the offending rows of `data` (class `gllvmTMB_response_support`). Such values were silently clamped to `[1e-12, 1 - 1e-12]` inside the likelihood. Part of #1485: the clamp itself in the TMB template remains.
* A phylo keyword `vcv =` that disagrees with the global `phylo_vcv =` now stops with class `gllvmTMB_phylo_vcv_conflict` instead of dropping the in-keyword matrix when the dimensions match (#1372).
* The default between-unit Psi of `latent(unique = TRUE)` is now kept for a single-trial binary trait whenever some (trait, unit) cell has more than one 0/1 row, as it already was for replicated ordinal traits. Replicated Bernoulli rows identify a per-unit variance. Psi is still skipped when every cell has one row. The skip note now states that condition and no longer points to `indep()`, which cannot be combined with `latent()` (#1591).
* `confirmatory_lambda()` no longer applies `+1` anchors by default (`anchors = NA`, zeros only). A `+1` anchor is an extra restriction on unit-variance latent axes, not a scale choice; anchors, including `anchors = NULL` auto-picking, are now an explicit opt-in. The `pin_top_one` convention of `suggest_lambda_constraint()` is documented the same way. `check_gllvmTMB()` no longer reports `near_zero_B_loading` / `near_zero_W_loading` for a diagonal loading fixed by `lambda_constraint`. Part of #1585: varimax-frame pins from `suggest_lambda_constraint()` and the svd restart under a mapped `theta_rr_B` remain open.
* `predict(newdata = )` now re-adds the `cluster2` diagonal tier (`diag_cluster2`), so `predict(fit, newdata = <training rows>)` equals `predict(fit)` exactly on a fit carrying it, instead of omitting it with a warning. The tiers still omitted (`equalto`, the `*_slope` blocks, the phylogenetic and SPDE slope blocks, kernel) are still named in the warning (part of #1138).
* `extract_repeatability()` (Wald and bootstrap), `bootstrap_Sigma(what = "ICC")` and `extract_ICC_site()` now add the estimated Gaussian (or lognormal) observation residual `sigma_eps^2` to the within-unit variance. With replicate rows inside a `unit_obs` record the reported repeatability was `v_B / (v_B + v_W)` and left measurement error out of the denominator, which inflated it (0.54 / 0.62 / 0.75 against a true 0.3 on the issue's data). Fits with one row per record fix `sigma_eps` near zero and are unchanged (#1569).
* The refusal for a slope-only term over a grouping column (`indep(0 + x | species)`, `latent(0 + x | species)`, a bare `(0 + x | species)`) no longer says to fit one covariate per term. It now names the route that fits, `animal_slope(x | species, A = A)` or `phylo_slope(x | species, tree = tree)` on a copy of the trait column, and the keyword-grid article documents that idiom (#1161). Phylogeny on the trait covariance `Sigma` is a separate, still open piece.
* `compare_loadings()` now matches rows by trait name when both matrices have row names (reordering `Lambda_a` to `Lambda_b`) and stops when the two row-name sets differ; unnamed input is still matched by position. `ridge_path()` sorts `tau` before refitting, so its rows and printed table run from the strongest penalty to the weakest, and no longer repeats the `extract_communality()` note once per `tau` (#1590).
* The once-per-session note for a species-level phylogenetic term plus `indep(0 + trait | species)` at `unit != species` no longer names `phylo_indep(species)` when you wrote `phylo_latent(..., unique = TRUE)`, no longer recommends `indep()` to a call that already uses it, and no longer prints internal slot names (`q_sp`, `p_it + q_it`). With the `unit != cluster` refusal (#1645) and the alt-refit warning rewording (#1679), this completes #1572.
* `extract_coevolution_modules()` now standardises the within-lineage blocks by the total covariance (shared plus the per-trait `Psi` diagonal) instead of the shared part alone. Standardising by the shared blocks gave singular values of exactly 1 whenever `d` was at most the number of traits per lineage. The singular values are now below 1 for a tier whose `Psi` is estimated above zero (for example `kernel_latent(..., unique = TRUE)`); a latent-only tier still returns 1 and the trait loadings are the informative output. The return documentation and the example say so (#1570).
* `simulate()` now redraws the SPDE spatial fields of `spatial_indep()`, `spatial_scalar()` and `spatial_latent()` (including its unique companion) from the fitted precision, instead of reusing the fitted field. Simulate-based intervals on those fits no longer rest on a conditional draw that understates between-unit variability. Slope-augmented SPDE fits still fall back to conditional simulation with a warning; the `simulate()` and `bootstrap_Sigma()` documentation no longer lists `phylo_diag` as unredrawn, which it already was. Part of #750 (a coverage study on a structured-Sigma scenario is still open).
* `vcov()` on a fit with no standard errors no longer suggests `method = "profile"`, which it does not accept. `extract_Sigma(part = "shared")` and `part = "unique"` no longer print that a link residual was added when that residual is only applied to `part = "total"` (#1580).
* An explicit `indep()` or `diag()` on single-observation ordinal traits is mapped off, with a warning, under the same identifiability gate as the default between-unit Psi. One observation per (trait, unit) cannot separate that diagonal from the fixed threshold scale (#1574).
* Bootstrap wrappers keep `nsim = 500`. That default no longer warns that it is too small. The warning names `nsim`, and the `profile_ci_total_variance()` hint is shown only when the bootstrap asks for Sigma diagonals. `bootstrap_Sigma()` still warns when `n_boot` is below 999 (#1576).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` pass the stored phylogeny inside the generated `phylo_*()` keyword. The refit no longer prints the global `phylo_vcv` / `phylo_tree` deprecation (#1568).
* `engine = "julia"` now stops on `REML = TRUE`, a non-`NULL` `lambda_constraint` and a non-`NULL` `known_V` (class `gllvmTMB_julia_unsupported_arg`) instead of silently ignoring them (#1347).
* `engine = "julia"` now also stops on `cluster2`, `phylo_vcv`, `phylo_tree`, `mesh` and `missing = miss_control(predictor = "model")` (class `gllvmTMB_julia_unsupported_arg`), and on non-default `d_B`, `d_W`, `init_strategy`, `start_method`, `aghq` and `aghq_ridge` in `gllvmTMBcontrol()` (class `gllvmTMB_julia_unsupported_control`). These were accepted and never reached GLLVModels.jl (#1347).
* The `gllvmTMB()` offset documentation now states that a nonzero offset is also accepted on the `binomial(cloglog)` arm inside an integrated `isdm_sources()` model (a change of support); no behaviour change (#946).
* `gllvmTMB_check_consistency()` now stops with a "simulation not available"
  error when the template cannot simulate new responses (it currently cannot),
  instead of returning `"information_matrix_singular"`, and stops with an error
  naming the parameter count when `n_sim` is not larger than it. Its help page
  now describes `$marginal_bias`, `$joint_p_value` and `estimate` as TMB
  defines them (#1582).
* `suggest_lambda_constraint()` and `suggest_lambda_constraints()` gain `unit_obs` to name the within-unit column on the formula path (default `"site_species"`, as in `gllvmTMB()`), and their no-term errors name the level as `"unit"` / `"unit_obs"` (#1587).
* `check_gllvmTMB()` no longer reports `boundary_flags` as `PASS` "none" while a `boundary_phi_*` dispersion-ceiling row is `WARN`: the summary row now turns `WARN` and names those rows. `print(fit)` also points to `gllvmTMB_diagnose(fit)` when the optimiser did not converge cleanly (#1351).
* `?compare_dep_vs_two_psi` and `?compare_indep_vs_two_psi` now say a flag means the two fits disagree, not that the paired model failed, and that the default `threshold = 0.10` is not calibrated (#1571).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` now return `lrt`, a one-row likelihood-ratio test of the paired fit against the refit (`chi2`, `df`, `p_value`, plus both log-likelihoods). The refit contains the paired fit for `dep`; for `indep` the paired fit is the larger model. `rel_disagreement` and `flag` are unchanged and remain descriptive. The chi-square reference is approximate at the boundary (#1571).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` now also return `boundary`, a list with `joint` and `alt` boundary flags for the paired fit and the refit, and print a note when either fit sits on a boundary: the likelihood-ratio `p_value` is unreliable there even when `pdHess` is `TRUE` (#1732).
* `loading_profile()` and `loading_ci(method = "profile")` now refit the model
  they profile: `unit_obs`, `REML` and `control` (including `loading_ridge`)
  are kept, so a `unit_obs`-tier profile no longer returns an all-`NA` curve and
  ridged and REML fits are profiled on their own objective. A valid call no
  longer warns once per loading or prints alias notices, failed refits are
  reported with the first error, and `level = "B"` / `"W"` are accepted as
  documented (#1584).
* `predict()` and `fitted()` no longer return the internal `species = "placeholder"` column on fits without a species/cluster grouping, nor the auto-generated `.family_wide_` column on wide mixed-family fits (#1406).

* `engine = "julia"` now stops on a missing fixed-effect covariate with the same message as the native engine, instead of sending the `NA` to the bridge (#1371).
* `poisson()` and `nbinom2()` fits now stop up front when the response has a negative or non-integer value, naming the family, instead of "All 1 restarts failed." (negative) or fitting silently (non-integer) (#1356).
* `binomial()` and `betabinomial()` now require an integer success count in `0..n_trials`. `nbinom1()` gets the same non-negative-integer check as `poisson()` / `nbinom2()`. `tweedie()` stops on a negative response (#1356).
* Breaking change: a binomial or betabinomial proportion with `weights = n` is now refused. Pass the integer success count as `y`, or use `cbind(successes, failures)`. The old path fitted the wrong model (#1356).

* A dense `vcv` / `phylo_vcv` passed to `phylo_scalar()`, `phylo_latent()` or
  `phylo_slope()` is now checked for positive semidefiniteness, and an
  indefinite matrix stops the fit with a message naming it, instead of
  returning a finite but meaningless log-likelihood (#1373).
* A trait factor with a level that has no rows now stops the fit with a message
  naming the empty level and advising `droplevels()`, instead of silently adding
  free parameters (inflated df and AIC, no standard errors) (#1387).
* `confint(fit, parm = "b_fix[1]")` now returns one row (profile and Wald)
  instead of profiling every fixed effect and then failing, and a fixed-effect
  `parm` profiles only the requested terms. Wald `Sigma_unit` on a `latent()`
  tier now says why the intervals are `NA` and names the routes that work, and
  a Sigma tier the fit lacks is an error naming the public tier (for example
  `unit_obs`) before any method runs (#1588).
* `confint(fit, parm = "rho:...")` now passes `link_residual` (`"auto"` by
  default, or `"none"`) to `extract_correlations()`. Before, the argument was
  dropped, `"none"` returned the `"auto"` interval, and the first call on a
  non-Gaussian fit warned about the `link_residual` default. Any other `parm`
  now warns (class `gllvmTMB_confint_link_residual_ignored`) that
  `link_residual` is ignored, instead of dropping it silently. Profiling an SD whose interval reaches zero no longer prints nlminb's
  `NA/NaN function evaluation` warning (#1588).
* `profile_targets()` lists each first cluster-tier SD once, as
  `sd_cluster[t]`. The legacy `sd_phy_unique[t]` label for the same parameter
  is no longer listed, but `confint()` and `confint_inspect()` still accept it
  (#1588).
* `predict(newdata = <wide data frame>)` on a `traits()` fit now stops with a message saying `newdata` must be long with a `trait` column (the help page says so too), instead of "object 'trait' not found" (#1412).
* The `\dontrun{}` examples of `extract_Omega()`, `extract_phylo_signal()`, `extract_proportions()`, `extract_loadings()`, `getLoadings()`, `getLV()` and `extract_residual_split()` now simulate their own data and build their own `fit` instead of using undefined objects (#1360).
* A missing or non-finite value in a random-slope covariate (for example `x` in
  `latent(1 + x | unit)`, `phylo_slope(x | species)`, `phylo_dep()` or the
  spatial slope terms) now stops the fit with a message naming the covariate,
  instead of the bare "All 1 restarts failed." (#1394, #1375).
* Help pages for the extractors now match behaviour: `?extract_Sigma_table`
  documents `validation_row`, the bootstrap intervals and that `entries` is
  ignored for `part = "unique"`; `?extract_Sigma` names kernel tiers as valid
  `level` values; `?extract_correlations` says point estimates only by default;
  `?extract_latent_scores` drops the `gllvmTMB_julia` claim and the literal
  TeX; `?extract_ordination` lists `row_id`, `row_index` and `temporal_sign`
  (#1579).
* `?make_cross_kernel` no longer calls the helper a "C0 coevolution prototype"
  or routes users only through `phylo_latent(..., vcv = K_star)`. The page now
  says the matrix can be passed to a `kernel_*()` term or to
  `phylo_latent(..., vcv = )` (#1579).
* A rank-deficient fixed-effect design is now caught under the default ML fit as
  well as `REML = TRUE`, with the classed error `gllvmTMB_rank_deficient_design`
  naming the redundant columns, instead of the reason-less "All 1 restarts
  failed." (#1388).

* `predict()` now warns when an argument is passed in `...` and ignored, and names
  the right spelling for the near misses `re.form` (use `re_form`) and `se_fit`
  (use `se.fit`); before, `re.form = NA` silently returned the conditional
  predictor. Estimates are unchanged (#1414).
* A factor or character response is no longer fitted silently as its integer level codes. `gllvmTMB()` now stops with the classed error `gllvmTMB_factor_response_unsupported`, naming the response column and asking for an explicit numeric conversion. Ordinal and multinomial responses still take factors (#1396).
* `sanity_multi()` no longer stops with "missing value where TRUE/FALSE needed" when the gradient is non-finite or cannot be computed. It reports the gradient row as FAIL, and `converged` is FALSE whenever any gradient entry is non-finite. `fit_health` still takes the largest finite gradient entry, so the two can differ when only some entries are non-finite (#1352).
* A positional `rho`, `coords` or `mesh` in a `spatial_*()` term (for example
  `spatial_dep(0 + trait | group, NULL, mesh, 0.5)`) is now read like the named
  spelling when the formula is desugared: `coords` and `mesh` are carried
  through, a positional `rho` other than 1 no longer triggers the "grouping
  token is ignored" notice, and a named `coords = NULL` no longer fails with
  "subscript out of bounds". A symbol `rho` (`rho = r`) is still treated as
  "not 1" there, because the desugar step has no formula environment to
  evaluate it in (#1493).
* `mi()` with a discrete predictor no longer returns `NA` conditional probabilities for the missing units when the model also has a random effect such as `latent()`; if the report cannot be evaluated, a warning is raised (#1368).

* Internal cross-validation now scores held-out binomial cells on the log
  scale from the linear predictor and link (logit, probit, cloglog). The score
  was recomputed from the response-scale probability, which rounds to exactly 1
  at probit `eta` of about 8.3 or logit `eta` of about 37, so a held-out miss
  scored `-Inf` while the fitted kernel stayed finite. Ordinary cells change
  only by rounding (#1489).
* `print()` and `summary()` now list each covariance term once: a single
  `indep(0 + trait | unit)` prints `Covstructs: indep_unit` (it printed
  `indep_unit, indep_unit`), and `latent(..., unique = TRUE)` prints
  `latent_unit` rather than its internal `latent_unit, indep_unit` split.
  `extract_cross_correlations()` no longer repeats `extract_Sigma()`'s
  link-residual notes on every call, matching `extract_correlations()`
  (part of #1580).
* `gllvmTMB_diagnose()` now reports `Sigma_B`, `Sigma_W` and the trait-pair
  correlations on the same scale as its communalities and the
  `extract_Sigma()` defaults, with the per-trait link residual included on
  non-Gaussian fits (a rank-1 binary fit printed +1.00 for every pair where
  `extract_Sigma()` gives 0.34). The report says which scale it uses, prints
  "showing 8 of N" when the pair list is truncated, labels the loadings check
  with the real number of factors instead of `d=B`, and `verbose = FALSE` no
  longer emits the link-residual message (#1586).
* `compare_dep_vs_two_psi()` now stops up front, with a classed error
  (`gllvmTMB_two_psi_unit_cluster`) that names both columns, when the fit's
  `unit` differs from its `cluster`. Before, the `dep` refit failed inside and
  the warning blamed an "unstable" alternative fit. `compare_indep_vs_two_psi()`
  supports this layout and is unchanged (#1572).
* The warning for a failed alternative refit in the two-psi cross-checks now
  reports a refit failure with the original error and no longer calls it an
  "unstable" fit, since the cause can be a layout or data restriction (#1572).
* A `lambda_constraint` that pins a diagonal loading `Lambda[k, k]` at 0 no
  longer leaves the free loadings on axis `k` stuck at exactly 0. They now
  start at 0.5, so the optimiser can move them; before, the fit reported
  convergence with that axis all zeros and a much lower log-likelihood. Part
  of #1585.

* `tidy(fit, "fixed")` no longer returns finite standard errors from a Hessian
  that is not positive definite (or from a missing `sdreport()`). `std.error`,
  `conf.low` and `conf.high` are `NA` and an `inference_status` column says
  why, as it already does for a weighted objective. Fits with a positive
  definite Hessian are unchanged. Part of #1351.
* `engine = "julia"` no longer returns a bridge fit that did not converge and has
  a non-finite log-likelihood. Such a fit (for example the `logLik = -Inf` result
  of a no-latent model) carries unestimated coefficients, so it now stops with
  the classed error `gllvmTMB_julia_nonfinite_fit` instead of being returned
  silently. Follow-up to #1562.

* A per-trait family list keyed by the trait column
  (`attr(fams, "family_var") <- "trait"`) now works when one trait is
  `multinomial()`. The list is matched against your own trait levels before the
  categorical response is expanded into contrast pseudo-traits, and the
  multinomial entry is carried to each of them; a list of the wrong length
  reports the count of your traits rather than the expanded count (#1575).
* The `sigma()` refusal methods are now registered from roxygen with
  `@exportS3Method stats::sigma`, matching the `stats::sigma` entries already in
  `NAMESPACE`, so `devtools::document()` no longer rewrites them. Behaviour is
  unchanged (#1558).
* `poisson()`, `zi_poisson()` and the uncensored rows of `censored_poisson()`
  stay finite when the linear predictor is far below zero. The row was
  `dpois(y, exp(eta))`, which forms `y * log(exp(eta))` and is `-Inf` once
  `exp(eta)` underflows (`eta` below about -745, with digits lost from -709).
  It is now written on the `eta` scale as `y * eta - exp(eta) - lgamma(y + 1)`,
  so ordinary fits change only by rounding (#1603).
* `engine = "julia"` with no `latent()` term now stops with
  `[GJL-GATE-NO-LATENT]` for every non-Gaussian family except NB2. GLLVModels.jl
  returned `logLik = -Inf` and `converged = FALSE` for Poisson, binomial, nb1,
  beta, Gamma and ordinal fits at latent rank 0, and R passed the object back
  with no error. NB2 matches `engine = "tmb"` there and is unchanged; Gaussian
  already refused inside Julia. Add a `latent()` term or use `engine = "tmb"`
  (#1562).
* `extract_communality()` and `extract_correlations()` now report the canonical
  tier name (`"unit"`, `"unit_obs"`) in the `tier` column instead of the
  deprecated internal code (`"B"`, `"W"`), and `extract_cutpoints()` no longer
  copies sdreport row names into its result (#1577).
* `simulate_site_trait()` builds its long-format data frame from preallocated
  columns instead of one `data.frame()` per row joined by `rbind()`, so 1.5k
  rows take a few milliseconds rather than about 0.3 s. Values, factor
  levels and the random-number draw order are unchanged; the old `rbind()`
  could leave scrambled character row names on larger outputs, which are now
  plain `1..n` (#1581).
* The Wald readers for communality and phylogenetic signal no longer return
  NA or NaN intervals from a covariance that is entirely non-finite: they stop
  with the classed `gllvmTMB_confint_nonfinite_se` error, as `confint()` and
  `extract_repeatability()` already do. A finite covariance from a Hessian that
  is not positive-definite (`pdHess = FALSE`) now raises the classed warning
  `gllvmTMB_wald_nonpd_hessian`; the interval is still returned (#1379).
* The Wald variance-proportion reader and the loading delta-method path
  (`loading_ci()`, `suggest_lambda_constraint()`) now apply the same gate: an
  all-non-finite covariance stops with `gllvmTMB_confint_nonfinite_se`, and
  `pdHess = FALSE` warns with `gllvmTMB_wald_nonpd_hessian` (#1379).
* Keyword deprecation messages no longer misfire. The documented
  `phylo(1 | g)` and `spatial(1 | g)` forms no longer warn about
  `phylo_scalar()` / `spatial_scalar()`, which the user never typed; the
  `gr()` and legacy `phylo(species)` alias messages recommend
  `phylo_indep(..., common = TRUE)` rather than the soft-deprecated
  `phylo_scalar()`; and the legacy `spatial(0 + trait | coords)` warning names
  the deprecated form and is attributed to the caller, not the package (#1557).
* `engine = "julia"` now refuses, instead of silently ignoring, `weights` for
  non-binomial families and non-default `gllvmTMBcontrol()` values of
  `optimizer`, `optArgs`, `init_jitter`, `start_from` and `se`. Each message
  names the argument and points to `engine = "tmb"` (#1347).
* Help pages for `gllvmTMB()`, `rotate_loadings()`, `compare_loadings()` and
  `ridge_path()` now match the code: every native fit has class
  `c("gllvmTMB_multi", "gllvmTMB")` (VA fits `c("gllvmTMB_va", "gllvmTMB")`);
  the implied covariance is unchanged under varimax but not promax;
  `compare_loadings()` returns `cor_per_factor` and matches named traits by
  name when both inputs have row names; `ridge_path()` sorts `tau` before
  refitting. The
  `rotate_loadings()` "not active" error names the level the user gave, not
  the internal code (#1590).
* `plot_loadings_confidence_eye()` called on a fitted model without `level =`
  no longer stops with "'arg' must be of length 1". Its default is now
  `level = "unit"`, matching `loading_ci()` and `flag_unreliable_loadings()`
  (#1583).
* Help pages for `dep()`, `phylo_dep()` and `spatial_dep()` now write the
  full-rank equivalent as `d = n_traits, unique = FALSE` instead of the invalid
  `d = T`; `?gr` says `cov =` is used unless a top-level `phylo_vcv` is also
  given; `?scalar` and `?phylo_scalar` say soft-deprecated rather than
  "Canonical" (#1560).
* `compare_dep_vs_two_psi()` and `compare_indep_vs_two_psi()` no longer warn
  "Unused optional grouping argument(s): unit_obs" on every call. The refit
  now passes `unit_obs` only when the generated alternative formula uses that
  column (#1568).
* `suggest_lambda_constraint(convention = "profile_retention")` no longer warns
  "Unused optional grouping argument(s)" or prints `rr()` / `diag()` deprecated-alias
  notes on its refits. The refits now pass `unit_obs` and `cluster` only when the
  formula uses them and rebuild the formula through `latent()` / `indep()`. The
  suggested matrix is unchanged. The formula path also accepts a named
  `unit_obs` column (#1587).
* `predict_cross_covariance()` now accepts `level = "phy"` on a fit with one
  `kernel_*()` tier, as `extract_Gamma()` and `extract_Sigma()` already did, and
  returns the same result as the tier's own name (for example `"cross"`).
  Previously it errored, naming only the tier name (#1578).

* `extract_Sigma()` no longer prints the "latent-only ... refit without
  `unique = FALSE`" advisory for a full-rank loading block. `dep()` is carried
  as a full-rank `rr` term with no diagonal, so the advisory fired on it even
  though no residual Psi is missing and following its advice would change the
  model. It now fires only for rank-deficient loadings (`d < n_traits`) (#1556).
* `slope_sd_ci()`: the print method no longer calls a loadings-only total
  "UNIQUE (Psi) ... only" (it decides from the `component` column, not an
  attribute), and the refusal for a fit with no random slopes recommends a
  `latent()` slope term instead of `indep()`, which refuses slopes (#1589).
* `slope_sd_ci(scale = "variance")` now keeps `total_sd` on the SD scale on
  every route, as `?slope_sd_ci` documents (it came back as a variance on the
  diagonal, phylo and loadings-only routes, and in the stale-fit fallback). The
  print header says "variances" under that scale. The refusals for a slope term
  in `indep()` and in a bare `(1 + x | g)` bar no longer recommend the
  soft-deprecated `unique(1 + x | g)` (#1589).
* Zero-truncated Poisson and NB2 likelihoods stay finite when the linear
  predictor is far below zero. The truncation term `log(1 - P(0))` was
  `logspace_sub(0, log P(0))`, whose derivatives grow like `1 / mu^k`: the
  Laplace gradient was NaN from `eta` near -237 and the objective from near
  -355, and below -745 the mean rounded to 0 and the term was `log(0)`. It is
  now computed from `log(-log P(0))`, by a series below -20 and by the old
  expression above it, so ordinary fits change only by rounding (#1483).
* A `student()` trait whose degrees of freedom run past the Gaussian limit
  (`report$df_student` is `Inf` once `log_df` exceeds about 709) is now
  treated as normal in the link-scale variance summaries and the
  distribution-argument accessor, instead of warning that the variance is
  undefined and returning `NA`. Exact residuals and simulation already did
  this. (#1487)

* The experimental VA route now honors the package's existing `optimizer` and
  `optArgs` controls for its four primary starts. Omitted `optimizer` keeps the
  family registry's automatic choice; explicit `nlminb` pins that solver, and
  `optimizer = "optim"` accepts `method = "BFGS"` or `"L-BFGS-B"` with native
  controls nested in `optArgs$control`. Unsupported or mismatched controls now
  fail before objective construction. `va_polish = TRUE` preserves the legacy
  secondary-solver sequence; setting it to `FALSE` disables every secondary
  solver for controlled comparisons. The default VA route, four-start
  agreement rule, family admission, and likelihood code are unchanged. This
  changes optimizer selection only; it does not establish VA accuracy,
  convergence, or inference claims. BFGS is opt-in and uses dense
  inverse-Hessian storage, so its memory cost grows quadratically with the
  parameter count. (#1595)

* Internal cross-validation now retains binomial trial totals in held-out
  scores and in all three null-model refits, including paired response
  expressions and single-column trial weights. Previously missing cells are
  excluded from each fold's scores. Grouped-binomial RMSE uses cell proportions;
  Brier, AUC and Tjur scores use trial frequencies and agree with explicitly
  expanded Bernoulli trials. Log scores remain conditional plug-in densities,
  without integrating parameter or latent uncertainty (#1496).

* Parametric bootstrap and response-refit helpers now preserve the fitted
  binomial trial totals for two-column responses, including wide `traits()`
  input and expressions such as `cbind(s, n - s)`. Non-unit single-column trial
  weights and retained missing-response masks are also passed to refits. These are
  corrections to simulation/refit inputs; non-Gaussian and mixed-family
  interval coverage remains uncertified (#1496).

* Multi-trial binomial counts can now be mixed with other families in one
  model, in long and wide format (#1494).
  - Wide `traits()` accepts `cbind(successes, failures)` pairs next to plain
    columns: `traits(cbind(s1, f1), mass, count) ~ ...` with a `family` list
    named by trait. Before, any `cbind()` inside `traits()` failed with
    "object 's1' not found".
  - In long format, a `cbind(value, failures)` response no longer treats every
    row as binomial. The second column is read only on `binomial()`,
    `betabinomial()` and `zi_binomial()` rows; on other rows it must be 0.
    Before, a negative Gaussian value or a zero count aborted the fit.
  - The second column is failures, not trials (use `cbind(s, trials - s)`).
    The fit is identical to the single-column `weights = trials` route.
  - `engine = "julia"` still requires every family to be binomial for a
    two-column response.

* A `spatial_*()` term with estimated or fixed non-unit `rho` no longer warns
  that its grouping token "is ignored". With `rho = NULL` or `rho = 0.5`, the
  name after `|` is the column that identifies each location, and the fit
  reads it; the warning stays for the default `rho = 1`, where the token
  really is ignored. The help pages for `spatial_latent()`, `spatial_indep()`
  and `spatial_dep()` now say so. An estimated-`rho` fit using the placeholder
  `| coords` fails if no location-ID column has that name; name the observed
  location column instead. This changes the notice and examples, not the
  model's covariance or fitted likelihood.

* Several likelihoods are now numerically stable at extreme parameter values
  that an optimiser can reach. Before, they lost precision or went flat there.
  - Binomial `logit` / `probit` no longer clamp the probability to
    `[1e-12, 1 - 1e-12]`. Past `|eta|` of 27.6 (logit) or 7 (probit) each
    observation used to contribute a constant with zero gradient, so a fit
    wandering into that tail was not pulled back (#1362). The same applies to
    the `log(1e-12)` floor on a multinomial observed category.
  - `nbinom2()`, `nbinom1()`, `zi_nbinom2()` and `truncated_nbinom2()` now reach
    their Poisson limit cleanly. `truncated_nbinom2()` could return a
    log-likelihood of `+Inf` at a dispersion of about 1e14 (#1363).
  - `student()` and `betabinomial()` no longer exceed their Gaussian / binomial
    limit at very large `df` / precision. Before, Student-t data with
    `df` above about 1e13 could score above the Gaussian maximum (#1364).
    Residuals for `betabinomial()` use the same stable form; their CDF could
    exceed 1 at a very large precision.
  - The phylogenetic and spatial intercept-slope correlation (`phylo_unique(1 +
    x | species)` and its spatial twin) stays finite as the correlation
    approaches +-1. It used to give an infinite objective from
    `|atanh(rho)|` of about 19.5 (#1386).
  At ordinary parameter values the log-likelihood agrees with the previous
  one to about 1e-10. **Fits change where a trait's dispersion runs to its
  limit.** That is common: an `nbinom2()` / `zi_nbinom2()` /
  `truncated_nbinom2()` / `betabinomial()` trait whose data show no extra
  variation sends its dispersion there. The old value was wrong by up to
  several log-likelihood units at such a point, so these fits can now report
  a different logLik, and some that stopped short of convergence now converge.
  The intercept-slope correlation is now bounded at `|rho| < 1 - 1e-6`, as for
  the temporal AR1 correlation.

* `engine = "julia"` fixes. Julia fits now support `tidy()` (point estimates
  for intercepts and covariate coefficients, latent standard deviations,
  dispersion and ordinal cutpoints) and
  `residuals(type = "simulation_rank")`, with the same terms, cutpoint labels
  and row order as `engine = "tmb"`. `check_gllvmTMB()` and the other
  functions that need a native TMB fit now explain that they need
  `engine = "tmb"`; before, they said the fit was not returned by
  `gllvmTMB()` (#1329). `ordinal_logit()` now passes the Julia family check.
  Before, the check rejected it while its error message listed "ordinal" as
  supported (#1332). Without fixed-effect covariates, the Julia route fits one
  Gamma shape shared by all traits, while `engine = "tmb"` fits one shape per
  trait. Multi-trait Gamma fits on that route are now refused by default
  instead of only warning; a fixed-effect `X` with at least one column fits
  per-trait shapes and is unaffected, and a zero-column or 2-D `X` now
  stops in R. `engine = "julia"` also checks each family's link against the
  link the Julia bridge fits, so `Gamma()` (inverse link),
  `poisson(link = "sqrt")` or `gaussian(link = "log")` are refused instead of
  being fitted silently with the bridge's own link; `Gamma(link = "log")` and
  probit/cloglog `binomial()` still fit (#1475). Set `options(gllvmTMB.julia_gamma_shared_shape =
  TRUE)` to fit the shared-shape model on purpose (#1334).
* **Behaviour change: eligible fits also try an SVD start.** A fit with an
  ordinary `latent()` block is now also optimised from a second, data-informed
  start. Its loadings and latent scores come from one singular value
  decomposition of the residual matrix. The fit selects among eligible starts,
  and `restart_history` labels the new start `"svd"`.
  Before this change, the default single start sometimes stopped at a lower
  local optimum while reporting `convergence = 0`, a positive-definite
  Hessian and a small gradient. On the reported Poisson cells, the new start
  reaches the optimum that `n_init = 10` and the Julia twin find. If both
  starts reach the same optimum, the default start's fit is returned
  unchanged. Eligible default fits now run one more optimisation; set
  `gllvmTMBcontrol(n_init = 1L, svd_start = FALSE)` for a single start. The new
  start uses no random numbers, so seeded `n_init` runs reproduce their
  jittered restarts. It does not replace multi-start checks: on negative
  binomial cells, only jittered restarts (`n_init = 10`) found the better
  optima (#1331).
  **Some default fits now land on a different, better optimum**, so their
  estimates and `logLik()` change. Use
  `gllvmTMBcontrol(n_init = 1L, svd_start = FALSE)` for a single start;
  results need not match an earlier package version exactly. Later restarts, svd or jittered, also no
  longer replace a converged fit with a non-converged one. With
  `engine = "julia"`, an explicit `svd_start = FALSE` or `n_init > 1` is now
  refused rather than silently ignored.

* Zero-inflated `zi_poisson()` and `zi_nbinom2()` fits, and
  `censored_poisson()` fits, now start their intercepts on the log scale.
  `zi_binomial()` starts from the empirical logit. Previously these fits
  started from the raw counts. The remaining non-converged zero-inflated
  fits stop where one unit's latent curvature has collapsed to near zero.
  There the Laplace log-likelihood has no maximum, so more random starts do
  not help. Such fits now record `fit_health$min_random_curvature`, warn
  with that cause, and fail a new `laplace_curvature` row in
  `check_gllvmTMB()` (#1330).

* Three converged-but-wrong optima are now prevented or reported.
  `Gamma()` and the `delta_gamma()` positive part use a numerically stable
  log-density: at a very large shape the old one lost all precision and could
  report a logLik of +1e16 that `n_init` restarts then picked as best (#1377).
  Such a shape is now reported as a `boundary_phi_gamma` boundary flag and a
  per-trait `check_gllvmTMB()` row. **Default change:** ordinary `latent()` no
  longer estimates its between-unit Psi for an `ordinal_probit()` /
  `ordinal_logit()` trait with one observation per unit. That variance only
  rescales the cutpoints, and leaving it free let Laplace drift to Psi in the
  hundreds with a logLik several hundred units too high (#1390). Fits with such
  traits change. `check_gllvmTMB()` gains a `laplace_accuracy` row. It
  re-evaluates the marginal logLik at the fitted parameters by adaptive
  Gauss-Hermite quadrature and warns when Laplace is optimistic, as on a probit
  two-factor fit that was 67 log-likelihood units too high (#1389).

* Neighbouring output and refit guards now reject fractional trait-pair indices,
  invalid bootstrap counts, conflicting mirrored correlation rows, and malformed
  retained ordination scores. Temporal ordination no longer silently ignores an
  unsupported component request. Legacy loading-ridge score uncertainty without
  matching curvature metadata is withheld, consistently with LV-effect output.
  Native bootstrap refits retain fitted ridge, integration, optimiser and REML
  settings; the internal LV prototype refuses MSPL inference instead of silently
  refitting a different estimator. No new SE fallback is introduced.

* Factor predictors in `lv = ~ group` now retain their formula contrasts
  when the intercept column is removed. Default treatment coding estimates
  level differences from the reference, avoiding the redundant full group
  indicators previously created internally. Explicit designs spanning a
  constant, including `lv = ~ 0 + group`, now fail with a clear error.
  Refit older factor-LV models; their separate group means were aliased
  with free trait intercepts (#1467).

* Predictor-informed latent models now show latent-axis predictor coefficients
  and trait-scale effects in `summary()`, including uncertainty status. Raw
  axis coefficients depend on orientation; trait effects use the response
  link scale. `ordiplot()` now draws a one-axis fit on a horizontal baseline
  and still rejects requests for an unavailable second axis (#1467).
  The summary header for a ridged fit now reports the unpenalised likelihood
  at its MAP point, consistently with `logLik()`, rather than the penalised
  optimisation criterion. Loading-ridge LV uncertainty uses retained
  penalised-Hessian metadata for local posterior standard deviations and
  delta-method trait effects, conditional on the chosen ridge scale.
  This approximation does not establish repeated-sampling coverage;
  older fits without the metadata withhold LV uncertainty. The latent-axis
  article now includes an explicit `loading_ridge = 2` sensitivity example
  for a 35-article, 22-word binomial model. Ordinary Laplace fits remain
  unpenalised by default.

* `extract_correlations()` now accepts `entries = "all"` for a complete
  symmetric table, or `entries = "offdiag"` for both directions without the
  diagonal. The default `entries = "unique"` preserves existing pair output.
  Mirrored rows retain their interval payload; fixed diagonal rows have no
  estimated interval. This also applies to ordinal models and point-only
  Julia bridge tables. Matrix correlation plots now honour
  `include_diagonal = FALSE` when supplied tables already contain self-pairs.
  Help and examples explain the layouts (issue #1469).

* `check_gllvmTMB()` now flags degenerate `ordinal_probit()` fits by default.
  The `ordinal_liability_loading` row already existed but both of its
  thresholds defaulted to `Inf`, so a fit with a unit-tier loading of 42 or 185
  (liability SD against a residual SD of 1) passed unflagged while the binomial
  screen caught the same defect. `ordinal_loading_absolute_thresh` now defaults
  to 30; `ordinal_loading_runaway_thresh` stays `Inf`. Scored per fit against
  known truth in simulations (n = 100, four traits, two latent variables), 30
  flagged 81% of degenerate fits and 0 of 122 recovered fits on fresh seeds,
  and 77% and about 3% on earlier pooled runs that include designs with
  genuinely large loadings. It misses degenerate fits whose largest loading is
  below 30, and every fit it flags or misses reports `convergence = 0`.
  Set `ordinal_loading_absolute_thresh = Inf` to turn it off. No fit-time
  warning is added, and `ordinal_logit()` is unaffected (#897).
* The fit-time runaway-loading warning for binomial fits is now shown once per
  session for each distinct dataset and model, not once per session. Before,
  the first runaway fit used up the warning and every later one in the same R
  session was silent: on `vegan::sipoo`, a probit `d = 2`, a probit `d = 1`
  (loading column norm 3.6e4) and a logit `d = 2` fit run in one session gave
  1, 0 and 0 warnings, while `check_gllvmTMB()` flagged all three. A re-fit of
  the same data and model stays quiet. The detector, its thresholds, the
  likelihood and the optimizer are unchanged; `gllvmTMBcontrol(warn_runaway =
  FALSE)` still silences it. Only runs of many different runaway datasets in
  one session will see more warnings than before (#1367).
* Multi-start fits (`gllvmTMBcontrol(n_init > 1)`) now rank restarts by the
  objective re-evaluated at each restart's returned parameters and return the
  TMB state of the selected restart. Previously a restart could win on an
  optimizer-reported value that `obj$fn(opt$par)` did not reproduce (a
  near-singular inner Laplace Hessian, seen with `student()`), so the returned
  fit could have a lower `logLik()` than the default single start (#1335).
  `restart_history$message` notes when the two values differed. The default
  `n_init = 1` path is unchanged by this fix; the current default is 3.
* When every restart fails, the error now lists each restart's objective,
  convergence code and optimizer message, instead of only
  "All N restarts failed." (#1333).

* `check_gllvmTMB()` now reports a `premature_termination` FAIL row, and
  `fit_health$converged` is `FALSE`, when the optimiser stops after at most two
  iterations at a non-finite or astronomically large (> 1e12) objective. This
  catches SPDE fits that returned `convergence == 0` after one iteration at
  objective ~1e21 (#1167). Diagnostic only: no optimiser setting, start value,
  estimate, or logLik changes, and healthy fits are unaffected. #897
  (ordinal_probit degeneracy detector) is intentionally not extended; see #1097.

* New warnings only (no behaviour change): zero-inflated fits (`zi_poisson()`,
  `zi_nbinom2()`, `zi_binomial()`) that stop with a non-zero optimiser code at
  an absurd point (max |gradient| > 1e3 or non-finite/huge objective) now warn
  with a next step (`n_init`, `start_method`) (#1330). The Julia route with
  multiple Gamma traits and no fixed-effect covariates is now refused by
  default; an explicit option permits its shared-shape model with a warning
  as described above (#1334).

* Temporal is an experimental sixth covariance-source row. The new
  `temporal_indep()`, `temporal_dep()`, and rank-one `temporal_latent()`
  providers accept Gaussian long and `traits(...)` wide calls. AR1 retains
  integer occasion gaps; OU uses user-supplied elapsed numeric time. With
  `temporal_latent(unique = TRUE)`, trait-diagonal Psi is correlated through
  the temporal kernel, rather than being IID occasion noise. The former
  rank-one AR1/IID-Psi prototype remains only as a named migration fixture.
  **In scope:** focused source parsing, native Gaussian likelihood oracles,
  simulation, labelled latent scores, training-data prediction, update, and
  ordinary unit/unit-observation composition. **Partial:** no general recovery,
  precision, calibration, or interval-coverage claim is made. **Not in scope:**
  temporal slopes, higher rank, or other families.
  **Locally verified only:** replicated AR1 `temporal_indep()` plus
  one labelled `kernel_indep()` term has a fixed-seed recovery and lifecycle
  fixture. A fixed, labelled `phylo_indep()` source can be supplied through
  `tree =` or `vcv =` inside its keyword and has focused local oracle,
  long/wide, simulation, update, and tree/dense-equivalence checks; its
  retained recovery gate failed and does not support a general recovery or
  coverage claim.
  A fixed `animal_indep()` source can likewise use in-keyword `pedigree =`,
  `A =`, or `Ainv =`; its dense oracle, source-provenance, lifecycle, and
  matrix-label checks are local only and its retained recovery gate failed.
  One fixed-mesh `spatial_indep()` term is also admitted, with local additive
  likelihood and lifecycle checks but a failed recovery gate. These four pairs
  require complete Gaussian identity-link data, native TMB/Laplace ML,
  at least two complete measurements per series--occasion, and `rho = 1`;
  the spatial route also requires non-proportional time and space contrasts.
  Other temporal/source modes, OU source combinations,
  cross-platform verification, and release remain pending.

* A new ordinal response family, `ordinal_logit()` -- the cumulative-**logit**
  analogue of the existing `ordinal_probit()` threshold model, family_id 20.
  It is a link swap on `ordinal_probit()`'s already-shipped
  Wright/Falconer/Hadfield cumulative-threshold machinery: the same
  per-trait cutpoint packing, reconstruction, and reporting
  (`extract_cutpoints()`, `report$ordinal_cutpoints`), the same
  `tau_1 = 0` fixed / `K - 2` free-cutpoint convention (Hadfield 2015 MEE
  6:706-714, eqn 9), and the same `K = 2` reduction (to
  `binomial(link = "logit")` here, vs. `binomial(link = "probit")` for
  `ordinal_probit()`) -- with the standard logistic CDF in place of the
  normal CDF. Its link-residual variance is `pi^2/3` exactly (vs.
  `ordinal_probit()`'s exact `1`), so `extract_Sigma(link_residual =
  "auto")` and `extract_phylo_signal()` add the correct fixed constant for
  each family. **Not to be confused with `cumulative_logit()`**, an
  unrelated *predictor*-model family for an ordered categorical missing
  covariate inside `mi()`/`impute_model()` -- `ordinal_logit()` is a
  *response* family for `gllvmTMB()`'s `family = ` argument; the two share
  no code path (see the naming note on both functions' help pages).
  **In scope:** Laplace estimation (the supported estimator for
  `ordinal_logit()`), the full covariance grid on the linear predictor (identical
  to every other family), fixed/random-effect recovery, cutpoint
  estimation and Wald standard errors via `extract_cutpoints()` (unchanged
  machinery, not a new interval method), and `fitted()`/
  `predict()`/`predict_missing()`/`simulate()`/
  `residuals(type = "randomized_quantile")`/`gllvmTMB_diagnose()` plumbing
  parity with `ordinal_probit()`. A trait must be owned entirely by one
  ordinal family; mixing `ordinal_probit()` and `ordinal_logit()` rows
  within one trait is refused, matching the existing refusal for mixing an
  ordinal family with a non-ordinal one. **Not in scope:** no NEW interval
  work on the cutpoints beyond what `ordinal_probit()` already has;
  `integration = "va"`, `aghq`, and `estimator = "mspl"` all remain
  unadmitted for `ordinal_logit()` by omission from their respective
  allowlists (the same default-refuse behaviour every unlisted family
  gets); the augmented (intercept + slope) random-regression path does not
  admit `ordinal_logit()` (a separate capability gate needing its own
  evidence); `gllvmTMB_diagnose()`'s ordinal loading-degeneracy screen
  (`ordinal_loading_runaway_thresh`/`ordinal_loading_absolute_thresh`)
  stays scoped to `ordinal_probit()` only -- its O2 arm's scale-free
  argument is specific to the probit link's exact unit residual variance
  and does not carry over to logit's `pi^2/3` without its own calibration
  campaign. The absolute threshold now defaults to 30 and the runaway
  threshold to `Inf`; this screen does not apply to ordinal-logit fits.
* New `select_lv()` and an expanded `anova.gllvmTMB_multi()` for choosing and
  testing the latent rank (number of ordination axes, `d`) of an ordinary
  `latent()` term. `select_lv(formula, data, ..., d_max,
  criterion = c("bic", "aic", "aicc"))` fits `d = 1, ..., d_max` by sweeping
  the formula's single `latent(...)` term and reports a tidy table (`npar`,
  `logLik`, AIC/BIC/AICc, convergence, positive-definite-Hessian, seconds)
  with the criterion-minimising `d` marked; a fit that fails to converge or
  has a confirmed non-positive-definite Hessian is excluded from selection
  (with a warning) but still shown. A converged fit with unknown Hessian status,
  such as one fitted with `se = FALSE`, remains eligible. For penalized fits,
  criteria use the unpenalized likelihood at penalized estimates; ordinary AIC/BIC
  interpretation does not apply. `anova.gllvmTMB_multi(object, ..., test =
  c("chibar", "chisq", "none"))` performs a sequential nested
  likelihood-ratio comparison: an ordinary fixed-effect (interior) step uses
  plain Wilks chi-square, and a rank step of exactly one new latent
  dimension uses the Self & Liang (1987) chi-bar-square mixture (new
  exported `chibar2_pvalue()`/`variance_lrt()`) as a documented
  approximation -- see `?anova.gllvmTMB_multi` for the exact caveat. **In
  scope:** ML-only comparisons (REML, LA-MSPL, mismatched integration
  engines/loading ridges, mismatched data or families, and non-nested fixed
  effects are all refused, naming the reason); a single-dimension rank step
  gets the chi-bar-square correction; `select_lv()` guards `d_max` against
  the number of traits before fitting. **Not in scope:** no interval on the
  selected `d`; no automatic model averaging across `d`; a rank step
  spanning more than one new dimension, or a step that changes both fixed
  effects and rank at once, is refused rather than approximated (compare in
  separate steps, or use `select_lv()`); structured source-specific latent
  terms (`phylo_latent()`, `spatial_latent()`, `kernel_latent()`,
  `animal_latent()`) are not swept by `select_lv()`. `AIC.gllvmTMB_multi`
  and `BIC.gllvmTMB_multi` are now exported via roxygen `@export` (an
  idiomatic NAMESPACE `S3method()` entry) instead of the previous manual
  `registerS3method()` call in `.onLoad()`, which is removed as redundant.
* New `extract_latent_scores()` returns fitted latent random-effect scores
  (`z_B` / `z_W` innovation modes) as an `n × K` matrix, or the generating
  draws from `simulate_site_trait()` via `truth$z_B` / `truth$z_W`. Point
  estimates match `extract_ordination(..., component = "innovation")` and
  `ordination_uncertainty()$scores`; uncertainty remains
  `ordination_uncertainty()` / `getLV(se = TRUE)`.
* New `ordination_uncertainty()`, matching GLLVModels.jl's function of the same
  name, reports the per-unit covariance of ordination
  (latent) scores, not just a point estimate -- the object needed to draw an
  uncertainty ellipse (not just an axis-aligned error bar) around a site in
  a biplot. **Estimand, stated plainly:** the conditional (posterior)
  covariance of a unit's latent-score random effect given the data and the
  fitted parameters -- a prediction-uncertainty statement about a random
  effect, not a sampling-distribution SE of a fixed quantity -- read from
  the fit's joint (fixed + random) precision matrix
  (`TMB::sdreport(getJointPrecision = TRUE)`). It generalises the existing
  `getLV(se = TRUE)` per-cell marginal SE to the full per-unit `K x K`
  covariance, including the cross-axis entry `getLV(se = TRUE)` cannot
  produce. **Rotation:** gllvmTMB's `latent()` loadings are pinned by a
  structural lower-triangular constraint up to a per-axis SIGN FLIP only
  (never a continuous rotation), so the returned covariance is valid for
  drawing ellipses around this fit's own (`rotate = "none"`) scores;
  rotated (`varimax`/`promax`) scores are not supported, matching
  `getLV(se = TRUE)`'s existing restriction. `ordiplot(ellipse = TRUE)`
  now draws that ellipse directly. **Scope boundary, stated honestly:** no
  `lower`/`upper` interval bound is returned and no repeated-sampling
  coverage has been measured for `se` or `cov` -- both are Wald/delta
  -method quantities, verified against an independent dense joint-precision
  inversion to numerical (not calibration) accuracy. Refused, each naming a
  working alternative, for `engine = "julia"` bridge fits,
  `integration = "va"` fits, `estimator = "mspl"` fits, likelihood-weighted
  fits, and predictor-informed `latent(..., lv = ~x)` fits. Neither the
  standard deviations nor the covariances have measured coverage; both are
  asymptotic-normal quantities.
* Three zero-inflated count families: `zi_poisson()`, `zi_nbinom2()`, and
  `zi_binomial()`. These are TRUE zero-inflation mixtures -- the ordinary
  count process is active at every observation, including `y = 0` -- and are
  distinct from the existing `delta_lognormal()`/`delta_gamma()` hurdle
  families, which have no second zero-generating process (see the family
  help and `vignette("current-limits", package = "gllvmTMB")` for the
  distinction). **In scope:** the count part carries everything the grammar
  allows (fixed effects, `latent()`, the full covariance grid, all three
  families' correlations reported on the count-process scale); `zi_nbinom2`
  reuses the ordinary per-trait `nbinom2()` dispersion convention; Laplace
  estimation only. **Not in scope:** no covariates or random effects on the
  structural-zero probability itself (`zi` is one logit-scale number per
  trait); `integration = "va"` and `estimator = "mspl"` both refuse zi_*
  families with a named reason; `aghq` DECLINES to a plain Laplace fit with
  a warning (it does not error) -- AGHQ's eligibility chain always declines
  rather than refuses, for every ineligible model, not only zi_*; no
  reported interval on `zi`; `zi_binomial()` refuses single-trial (0/1) response data (the mixture
  is not identified there) and names plain `binomial()` as the working
  alternative. `fitted()`/`predict(type = "response")` report
  `(1 - zi) * mu`; `simulate()` and `residuals(type = "randomized_quantile")`
  are wired for all three; `check_gllvmTMB()` flags a `zi` pinned near 0 or 1.
* `censored_poisson()` is now a runtime-admitted family (log link only), not
  a constructor-only stub -- it previously failed loud with "Unsupported
  family". **In scope: right-censoring only.** Supply the
  response as `cbind(y, censored) ~ ...`, where column 1 is the observed
  count (uncensored rows) or the censoring limit (right-censored rows) and
  column 2 is a strict `{0, 1}` right-censoring indicator; a plain
  `y ~ ...` response treats every row as uncensored, reproducing
  `poisson()` exactly (verified numerically identical). The density uses the
  Poisson-Gamma duality `log P(Y >= C) = log pgamma(mu, shape = C, scale =
  1)`; `fitted()`/`predict(type = "response")` report the mean of the
  underlying uncensored process (`exp(eta)`), matching how
  `truncated_poisson()` already reports its untruncated mean, not a
  censoring-adjusted expectation. **Not in scope:** left-censoring and
  interval-censoring; a calibrated interval; `integration = "va"` and
  `estimator = "mspl"` both refuse this family (by omission, same mechanism
  as the zi_* families above); `aghq` DECLINES to a plain Laplace fit with a
  warning; `predictive_check(type = "rootogram")` does not admit it
  (censored rows carry no observed count to histogram). `simulate()` and
  `residuals(type = "randomized_quantile")` are wired.
* Several refusals now name a route that actually fits, instead of pointing at
  keywords that refuse the same input. An augmented-LHS formula such as
  `indep(1 + x | trait)` or `phylo_indep(0 + trait + trait:x | species)` now
  redirects to the response-column slope grammar (`slope()`/`phylo_slope()`/
  `animal_slope()`) when grouped by the trait column, or to the group-axis
  form (`phylo_slope(x | group, tree = tree)`) otherwise -- previously both
  cases pointed at `*_indep`/`*_latent`/`*_dep`, which also refuse a slope
  LHS. A random-effect grouping column whose values are identical to the
  trait column now aborts explaining the fixed/random intercept collision,
  instead of fitting a silently meaningless model. `spatial_*()` keywords
  warn once for the default `rho = 1` when their `| token` grouping is not
  the canonical `coords` spelling; with estimated or fixed non-unit `rho`,
  the grouping column identifies locations as described above. `gllvmTMB_diagnose()`'s runaway-loading advice now
  names `loading_ridge` (the integration-neutral spelling) instead of the
  AGHQ-specific `aghq_ridge`, and, only for fits where it actually applies --
  `latent(..., unique = FALSE)` models with at least 100 units and a latent
  rank of 2 or fewer -- mentions `integration = "va"` as a tuning-free
  alternative. A further batch of bare aborts across
  `R/gllvmTMB.R`, `R/parse-multi-formula.R`, `R/isdm-sources.R`,
  `R/family-cdf-args.R`, `R/fit-multi.R`, `R/methods-gllvmTMB.R` and
  `R/suggest-lambda-constraint.R` now say what to try next.
* Removed the accidentally-exported internal helpers `.proportions_wald_ci()`
  and `.proportions_bootstrap_ci()` (dot-prefixed, undocumented, no known
  external caller). The same numbers stay reachable through the public route:
  `confint(fit, parm = "proportion[:trait]", method = "wald")` or
  `method = "bootstrap"` returns the same per-(trait, component) variance-
  proportion intervals, and `extract_proportions()` returns the point
  estimates they are built from.
* `meta_known_V()` and `kernel_unique()` now warn, once per session, when
  called directly (via `lifecycle::deprecate_soft()`), naming their current
  replacements `meta_V()` and `kernel_indep()` /
  `kernel_latent(..., unique = TRUE)`. Both remain accepted compatibility
  syntax and keep fitting the same model; used inside a formula,
  `kernel_unique()` still separately warns the way it already did, which is
  unchanged by this.
* Corrected an internal evidence citation for the cross-lineage coevolution
  extractor (`extract_Gamma()`): it had pointed at an internal example
  article that was actually removed when the public article set was
  finalized at 0.5.0. The test-based evidence for this feature is unaffected
  and the feature itself has not changed; only the stale citation, and the
  internal tracking status it supported, are corrected.
* `gllvmTMB()`'s `unit` argument no longer defaults to `"site"`. Omitting
  `unit` when `data` has a literal `"site"` column still
  works via a deprecated implicit fallback (a one-time warning); pass
  `unit = "site"` explicitly to silence it. When `data` has no `"site"`
  column, omitting `unit` now aborts naming the argument, instead of failing
  later with an opaque "column not found" error. The deprecated implicit
  fallback remains available. `ridge_path()` and `suggest_lambda_constraint(s)()` carry
  the same change through their own `unit` defaults.
* Structured trait-intercept `phylo_*`, `animal_*`, `kernel_*` and `spatial_*` terms accept
  fixed `rho` between zero and one. This reduces covariance between source
  levels while preserving their marginal variances and the full trait
  covariance, including a latent term's Psi companion. Ordinary intercept
  effects remain separate. Omitted rho and explicit one retain the existing
  fitted model; coefficient-helper defaults are unchanged.
* `rho = NULL` estimates one source strength in the admitted native Gaussian
  design: complete replicated trait vectors, one known source with nonzero
  between-group relationships, retained observation residuals, and no competing
  ordinary covariance. Estimated latent terms initially require rank one and
  at least four traits. Optimizer success does not establish identification
  or accurate recovery; source-specific recovery evidence remains limited.
* Simulation, known-level prediction and `extract_Sigma()` account for the
  whole attenuated covariance. The extractor reports source strength separately
  from trait covariance. Source-allocation summaries and automatic refits that
  do not preserve attenuation give typed limitations. Source-strength intervals,
  augmented slopes and new ancestral predictions are not included. Spatial
  range remains separately estimated. In the frozen Gaussian spatial study,
  every estimated-rho cell was partial or blocked (14 partial, 2 blocked; no
  passing cell), so this release makes no spatial range–rho recovery claim.
  Attenuated spatial prediction requires known locations. See the new
  source-strength worked example for long and wide calls.
* `predict(newdata)` keeps one row for every row of `newdata`. A missing
  covariate stays `NA` in that row instead of dropping it and recycling the
  shorter prediction vector onto the wrong places. Data-dependent transforms
  in the fixed formula (`scale()`, `poly()`, `ns()`) reuse the training
  centre, scale and basis, so a row's prediction no longer depends on which
  other rows travel with it, and a one-row `newdata` works. Character
  predictors use the training levels, so a grid that omits the baseline
  level is no longer silently predicted as the baseline. User-set factor
  contrasts (for example `contr.sum`) are copied onto the restored factor,
  so `predict(fit, newdata = training)` matches the training predictions.
  **In scope:** the native `predict(newdata)` fixed-effect design, including
  `simulate(newdata)` which calls `predict()`, and the temporal-forecast
  design rebuild that uses the same helpers. **Not in scope:**
  `engine = "julia"` still refuses `newdata`; `fitted()` and `residuals()`
  stay training-row methods. Point prediction only; prediction intervals
  are unchanged.

# gllvmTMB 0.7.1 (release candidate)

This candidate is a narrow trust-release closure. It adds no new response
family, likelihood, integration engine, random-slope capability, iSDM route,
or broad `predict(newdata = )` claim. No CRAN submission, tag, or public
release accompanies this candidate.

## Changed

* **Integrated-SDM point prediction now preserves fitted source-observation
  effects on prepared `newdata`.** The public `gllvmTMB(..., family =
  isdm_sources(...))` route reconstructs each source formula from its fitted
  terms, factor levels, contrasts, and retained columns. Prediction grids no
  longer need a dummy response column. Unknown sources, missing source
  covariates, unseen factor levels on rows where that source is active, and
  ambiguous encoded source-column names fail with typed errors; an all-missing
  declared source-by-trait arm is also
  refused before fitting. This is a point-prediction and safety repair, not a
  recovery promotion: held-out spatial accuracy and calibrated map intervals
  remain unverified, spatial slopes remain outside the admitted prediction
  tier, and users continue to supply their own prepared `newdata` grids.

* **Public response-column coefficient models.** `column_coef()` fits IID
  response-column random intercepts and slopes. `phylo_coef()` uses
  `K_rho = rho K + (1-rho) diag(K)` with fixed numeric `rho` or one estimated
  interior value; `animal_coef()` uses the same covariance-scale mixture from
  exactly one pedigree, relationship covariance `A`, or precision `Ainv`, with
  fixed numeric `rho`; `kernel_coef()` uses one labelled dense kernel with
  fixed numeric `rho` or one estimated interior value, retaining its supplied
  marginal scale; and `spatial_coef()` uses one labelled response-column mesh
  with fixed `rho = 1`, jointly estimating the projected-SPDE range and the
  coefficient-basis covariance. All five use the ordinary `gllvmTMB()` entry point with
  long or `traits(...)` wide data, and
  `extract_Sigma(level = "column_coef")` returns the ordered coefficient
  covariance, source, and `rho`. This is Gaussian point estimation only:
  intervals, non-Gaussian responses, and spatial IID mixtures remain
  unavailable. The
  existing `*_slope()` family remains current, warning-free, and
  non-deprecated. Exact compatibility is preserved at the no-intercept
  dense-`vcv`, `rho = 1` endpoint through the released `phylo_slope()`
  conditioning `K + 1e-8 I`; the matching no-intercept dense-`A` animal
  endpoint inherits `A + 1e-8 I` from `animal_slope()`. Other coefficient
  routes use the raw covariance-scale mixture. The no-intercept
  `kernel_coef(..., rho = 1)` endpoint is exactly the released
  `kernel_slope()` route and uses raw `K` without either ridge.
  The matching no-intercept `spatial_coef(..., rho = 1)` endpoint is exactly
  the released `spatial_slope()` projected-SPDE route. Intercept-bearing
  spatial fits add an all-ones coefficient-basis column without changing the
  spatial source normalization.

* **Predictor-informed latent axes now compose across registered native
  response families.** One complete-response ordinary unit-tier `latent(...,
  lv = ~ x)` block may combine registered family/link rows. The loadings-only
  `unique = FALSE` form admits ranks through the number of logical responses;
  the ordinary automatic `Psi` form additionally requires that its free
  loading and diagonal parameters do not exceed the available covariance
  moments. The existing cross-family correlation route
  is unchanged; the upgraded article now shows that same fit reporting both
  shared correlations and rotation-invariant `B_lv = Lambda alpha^T` effects.
  Gaussian and lognormal responses use separate within-family residual-scale
  slots when they coexist because one is on the raw scale and the other on
  `log(y)`. Live canaries cover every registered native family, but broad
  arbitrary-composition recovery and interval calibration remain partial.
  Missing responses or LV predictors, fixed `X + X_lv`, REML, extra covariance
  tiers, and structured-source `lv` remain unsupported.

* **Added an evaluated guide to predictor-informed latent ecological axes.**
  The guide teaches the ordinary native Gaussian route through the
  rotation-invariant trait-scale effect `B_lv = Lambda alpha^T`, alongside
  the decomposition of each latent score into its predictor-informed mean and
  innovation. Existing interval evidence remains limited to the named native
  Gaussian cells and rank-1 multi-trial binomial logit, probit, and cloglog
  cells. The Julia bridge remains a complete-response, loadings-only point
  route with optional uncalibrated Wald plumbing; broader families, masks,
  tiers, REML, profile, and bootstrap inference are outside this guide.

* **Explicitly unused optional grouping slots now warn (#1190).** Supplying
  `unit_obs` or `cluster` is useful only when a covariance keyword consumes
  that column. If no keyword does, `gllvmTMB()` now warns and tells the caller
  to omit the slot or use its column in the intended keyword. Omitted and
  explicit-`NULL` slots remain silent; the warning does not change the model,
  likelihood, or parameterisation.

* **`extract_Sigma_B()` and `extract_Sigma_W()` remain soft-deprecated
  compatibility wrappers (#1194).** They stay exported and retain their
  historical return names. Their help now gives the direct migration to
  `extract_Sigma(fit, level = "unit")` or `extract_Sigma(fit, level =
  "unit_obs")`; ordinary package summaries and residual helpers do not emit
  the wrapper warning.

* **Variational approximation remains an opt-in experimental route (#1189).**
  Native Laplace remains the default. This candidate makes no VA calibration,
  standard-error, confidence-interval, low-prevalence, or MSPL claim.

## Scope boundary

Existing random-slope documentation and existing MSPL material are retained.
They are not new 0.7.1 capability claims: MSPL remains opt-in experimental,
and this candidate neither expands nor promotes either topic.

# gllvmTMB 0.7.0 (development history retained for provenance)

* **Response-column slope helpers.** `slope()`, `phylo_slope()`,
  `animal_slope()`, `kernel_slope()`, and `spatial_slope()` support Gaussian
  long-format, predictor-only slopes when the RHS is the resolved response
  column. Wide-data syntax, non-Gaussian column slopes, and uncertainty
  intervals for the predictor covariance remain deferred.

* **`extract_Sigma_B()` / `extract_Sigma_W()` now warn on call (#1194).**
  The wrappers stay exported and still return the historical `Sigma_B` /
  `R_B` and `Sigma_W` / `R_W` names. Callers of the old spelling now see
  `lifecycle::deprecate_soft()` pointing at `extract_Sigma(fit, level =
  "unit")` / `level = "unit_obs"`. Runtime warning only; no unexport.

* **The augmented-LHS parser guard now honours a non-default `trait =`
  column (#1188).** `.assert_no_augmented_lhs()` decided whether a bare
  covstruct keyword (`latent`, `unique`, `indep`, `dep`, `scalar`,
  `spatial_dep`) was written in the supported per-trait-intercept form
  `0 + trait | g` by comparing the LHS symbol against the **string
  literal** `"trait"`, never consulting the resolved `trait =` argument.
  A user with `trait = "variable"` writing the CORRECT long-format spec
  `latent(0 + variable | unit, d = K)` was falsely rejected as an
  unsupported augmented LHS, and was left with no way to write per-trait
  intercepts in long format under their own column name. The guard now
  accepts either the resolved trait column name or the literal
  `"trait"`, and its abort message names the user's own trait column.
  ⚠️ This blocked an external user from writing a correct model and led
  to a wrong published analysis (the fallback spec collapsed 29 per-item
  intercepts to one shared intercept). On the reporter's direct refit,
  the d = 2 LV1-loading/prevalence association fell from R² = 0.742 with
  the shared-intercept specification to R² = 0.125 with per-item
  intercepts. Thanks to @iwogross for the report.

* **`gllvmTMB()`'s `unit_obs` and `cluster` arguments now default to
  `NULL` instead of the concrete strings `"site_species"` / `"species"`.**
  Both slots are optional -- most callers have no reason to supply them --
  but a default that reads as a required column name invites callers to
  manufacture columns just to satisfy the signature. An external systematic
  map user (paper x item design, no sites, no species) wrote
  `site_species = paste(study_ID, variable, sep = "_")` purely because
  `unit_obs` defaulted to `"site_species"`, and set `cluster = "variable"`;
  neither column had any meaning in the design or any effect on the fit.
  ⚠️ **API/signature change; fitting behaviour preserved.** The visible
  defaults are now `NULL`, while omitted and explicit-`NULL` calls still
  resolve internally to `"site_species"` / `"species"`. Existing calls
  that relied on or explicitly supplied those historical names fit
  bit-identically. Also fixed: the "Column %s not found in data" error,
   which never said which argument wanted the column, now names the argument
   (`trait`, `unit`, or `unit_obs`) and the value that was looked for.

* **`mesh=` with no spatial term is no longer silently ignored (#1165).**
  Mesh validation used to run only when a `spatial_*()` term was present,
  so `gllvmTMB(mesh = <raw fmesher mesh>)` with an ordinary non-spatial
  formula fitted identically to the no-mesh call -- a clean converged
  fit, and no signal that the spatial mechanism never ran. ⚠️
  **Behaviour change:** a supplied mesh and no spatial term now warns,
  naming both possible mistakes (the formula is missing a
  `spatial_*()` term, or `mesh` was left over from a term that was
  removed). A raw fmesher/INLA mesh is then rejected with the existing
  `make_mesh()` error -- the check that already ran when a spatial term
  *was* present. A valid `make_mesh()` object still fits as a
  non-spatial model after the warning. Fits with a spatial term, and
  fits with `mesh = NULL`, are unchanged.

* **`predict(newdata = )` now also re-adds ordinary `(1 | group)` random
  intercepts (#1138).** This corrects an earlier entry, which recorded the
  `re_int` tier as unreachable because "its group mapping is not a top-level
  field on the fit". **That was wrong** -- `fit$re_int` carries `groups`,
  `n_groups` and `offsets`, which is exactly what is needed. The tier is now
  reconstructed and held to the same acceptance test as the others:
  `predict(newdata = training rows)` reproduces `report$eta` exactly,
  including with **several** `(1 | g)` terms, which is the case that
  exercises the end-to-end packing via `re_int_offsets` -- an off-by-one
  there would give a plausible value for the first term and a silently wrong
  one for the second. An unseen level in a grouping factor still aborts, as
  it did before: for an arbitrary grouping factor there is no defined
  fixed-effects fallback, so refusing beats guessing.

* **`predict(newdata = )` no longer requires the response column (#1154).**
  A prediction grid has no response by construction -- that is the point of
  predicting on one -- but the newdata path built its design matrix with
  `model.matrix()` on the two-sided model formula, which constructs a
  `model.frame()` first and so evaluates the left-hand side. Predicting on a
  grid failed with `object '<response>' not found`, and the workaround (add
  a dummy column) was undiscoverable from the error and left the reader
  wondering whether the placeholder affected the prediction. The design is
  now built from the right-hand side only. Predictions are unchanged where
  the column was present.

* **`predict()` and `fitted()` now return the family/source column on
  mixed-family fits, and the effort-free scale is documented (#1133).** On an
  `isdm_sources()` fit the `est` column mixes scales by design -- Poisson
  expected counts beside cloglog detection probabilities -- and the in-sample
  path returned no column saying which row was which. The `newdata` path
  always did (it returns all of `newdata`), so the **default** call, and
  `fitted()` which wraps it, were the ones missing the label. The fit's
  `family_var` column is now carried through; `est` remains the last column
  and its values are unchanged. **Fits with no `family_var` column --
  every single-family fit -- return exactly what they always did.**
  Separately, `?predict.gllvmTMB_multi` now documents that `type =
  "response"` includes the row's offset (so it is an expected count *at that
  effort*), and that the effort-free / relative-intensity scale is obtained
  by zeroing the offset variable in `newdata` -- exact, because the offset is
  re-evaluated against `newdata`, which is why no new `type =` is needed.


* **`vignette("response-families")` gains seven compact worked examples,
  one per family-specific dispersion trap (#1082).** Gamma (`phi_gamma` is
  a shape, not a dispersion), student (`sigma_student` is a scale, not the
  response SD), Beta (`phi_beta` is a precision; boundary 0/1 values are
  not Beta data), multi-trial binomial (`cbind()` vs `weights = n_trials`,
  and a now-fixed `simulate()` gotcha for older saved draws),
  `ordinal_probit()` (cutpoints depend on which categories are actually
  observed, per trait), the truncated count families (`phi_truncnb2` is
  its own vector, separate from `phi_nbinom2`), and `delta_gamma()`
  (`phi_gamma_delta` is a CV, the inverse-square of its near-identical
  neighbor `phi_gamma`) each get a minimal runnable fit and the documented
  route to reading its dispersion. The `residuals(type =
  "randomized_quantile")` diagnostics comment is also corrected: exact
  residuals cover 13 families now, not the 4 it previously named. These
  are worked examples of point estimation and fitted diagnostics, not an
  evidence-tier promotion.
* **`predict(newdata = )` now re-adds three more random-effect tiers, and
  `propto` is no longer skipped for every row when the first row has an
  unseen species (#1138, #1132).** `diag_species`, `rr_W` and `diag_W` are
  reconstructed on the `newdata` path, each pinned by the same acceptance
  test the SPDE tier had to meet: `predict(newdata = training rows)` must
  reproduce `report$eta` **exactly**. That standard matters here because
  `q_sp` is indexed `(trait, species)` -- the transpose of `p_phy` -- so a
  swapped index would still yield a plausible non-zero contribution.
  The `rr_W`/`diag_W` pair is keyed on the unit-observation column and is
  added only when `newdata` carries it; otherwise the existing warning names
  them as omitted. Also fixed: the `propto` re-add was gated on
  `!is.na(sp_id[1])` -- row *one* only -- so a single unseen species in the
  first row silently dropped the tier for the whole frame; each row is now
  guarded on its own.
  Still deliberately not re-added, and still warned about: `equalto` (indexed
  by observation, so it has no meaning for new rows), and `diag_cluster2` /
  the `*_slope` and phylo-diagonal blocks, whose reshape conventions are not
  established (see `getREsd()`).

* **Boundary screening now sees two spatial/kernel Psi companions it
  previously missed, and `check_gllvmTMB()`'s spatial psi row no longer
  returns zero rows (#1119).** ⚠️ **Behaviour change:** fits that previously
  passed clean may now emit new boundary flags / WARN rows. Two real,
  non-trivial quantities were absent from `.gllvmTMB_boundary_flags()`'s
  screening list entirely: `sd_spde_unique` (the spatial `*_unique()` Psi
  companion) and `sd_kernel_diag` (its multi-kernel analogue) -- a
  collapsed spatial or kernel Psi went unflagged. Both are now screened;
  `sd_kernel_diag` is filtered to only the tiers that actually carry a
  fitted diag, since the current multi-kernel grammar cannot request one
  yet (it is otherwise always an all-zero placeholder that would false-fire
  on every 2+-named-kernel fit). Separately, `check_gllvmTMB()`'s own
  `spatial` psi row used the dead literal `"sd_spde"` -- no such name is
  ever REPORTed (the real name is `sd_spde_unique`) -- so it silently
  produced zero rows (no PASS, no WARN) for every spatial fixture; it now
  reports correctly. The dead literals `"sd_phy"` / `"sd_spde"` are also
  removed from `.gllvmTMB_boundary_flags()`'s own list (they never matched
  a REPORTed name there either; `sd_phy_diag` and `sd_spde_b` were already
  screened under their real names).

* **Unnamed mixed-family `family = list(...)` lists no longer silently
  swap which family fits which trait (#1120).** `.align_mixed_family_list()`
  left an unnamed family list unchanged, while the selector column's levels
  for a character column were built via `sort(unique(...))` -- alphabetical,
  not the user's list order. A fit such as `family = list(student(),
  gaussian())` against a plain character `family` column
  `rep(c("student", "gaussian"), each = n)` silently fit the student data as
  Gaussian and the Gaussian data as Student-t: zero warnings, a converged
  fit, every downstream quantity wrong. This belongs to a recurring class in
  this package -- **the code chose a fallback and then reported success** --
  alongside `fitted()`'s and `deviance()`'s silent `NULL` (#1114, #1118);
  the reassuring-message variants (a converged fit, a clean summary) are the
  dangerous form, because nothing about the output signals that a guess was
  made.
  **This is a behaviour change, but not a blanket one**: an unnamed list is
  now validated by computing BOTH the order the list was written in and the
  order implied by each family object's own name (e.g. a `"student"` level
  naturally means `student()`). When they agree, nothing was ever
  ambiguous and the fit proceeds exactly as before -- most existing code,
  including every other mixed-family test in this package's own suite,
  already writes list order to match level order and is unaffected. When
  they disagree, that disagreement IS the #1120 defect firing, and the fit
  now errors (class `gllvmTMB_mixed_family_unnamed_ambiguous`) showing both
  readings explicitly and telling the user to name the list
  (`list(student = student(), gaussian = gaussian())`) or supply an
  explicit factor. Selector columns with no name evidence at all (e.g.
  arbitrary labels like `"count"`/`"binary"`) still use list order, but the
  resolved pairing is now reported once so it is auditable rather than
  assumed. A level whose text matches more than one family object's name,
  or a list where some levels have name evidence and others don't, is
  refused as ambiguous rather than partially guessed. The same defect
  pattern existed a second time, independently, in the multinomial
  mixed-family trait-identification path (`expand_multinomial_response()`,
  `R/gllvmTMB.R`, reachable before `.align_mixed_family_list()` runs) and is
  fixed the same way.
* **`predict(newdata = )` no longer silently drops the spatial field,
  ignores `re_form`, or applies the wrong arm's inverse link (#1132).**
  Three defects in one function, all measured in Design 126 §3:
  - The `newdata` branch re-added only the `rr_B`, `diag_B` and `propto`
    tiers out of ~37, so a **spatial fit's SPDE field was absent from every
    `newdata` prediction -- at training locations too** -- while the branch
    reported that random effects had been added. Measured on a converged
    spatial fit: dropped-piece sd 0.381 against a linear-predictor sd of
    0.949, and reproduced independently on a plain `gaussian()` spatial fit
    (sd 0.516 vs 0.786). The SPDE contribution is now re-added by rebuilding
    the mesh projection with `fmesher::fm_basis()`, and any remaining active
    tier this path cannot reconstruct now raises a warning **naming it**
    rather than vanishing. `newdata = NULL` was always correct and is
    unchanged.
  - `re_form` was read only on the `newdata` path, and there only as the
    literal `~ 0`. On the package's default calling convention
    `predict(fit, re_form = ~ 0)` therefore returned the full conditional
    predictor, contradicting the documentation; `NA` -- a documented form --
    and numeric `0` were ignored on both paths. All three forms are now
    honoured on both paths, and an unrecognised value warns instead of
    silently including the random effects. **This changes the numbers
    returned by existing `re_form = ~ 0` calls**, including
    `fitted(object, re_form = ~ 0)`, which forwards to the same path.
  - `type = "response"` on `newdata` reduced the per-row family/link ids to
    a per-trait *modal* id, which cannot represent an `isdm_sources()` fit
    (the family varies by source *within* trait). Detection-arm rows were
    returned through the count arm's inverse link, giving "probabilities" in
    [0.253, 2.32] -- above 1, silently. The ids are now recovered per row
    from the fit's `family_var` column, keeping each `(family, link)` pair
    together. Single-family and by-trait fits are unaffected.
  - Also fixed in the same block: with an active `lv_B` score mean, the
    `rr_B` re-add used the `z_B` innovation alone and dropped the
    predictor-informed mean `X_lv_B alpha_lv_B`; it now uses the reported
    `U_B_total`.

* **BEHAVIOUR CHANGE: `gllvmTMB_conditional_residual_saturated` now also
  warns for Gamma, Beta, and student-t fits (#1083).** A diagonal random
  effect indexed at the observed (unit x trait) resolution
  (`latent(0 + trait | unit, d = 1)` with the default `unique = TRUE`)
  perfectly interpolates every observation, driving the family's
  dispersion/scale parameter toward a degenerate confound: `sigma_eps -> 0`
  for gaussian/lognormal, Gamma's shape -> Inf, Beta's precision -> Inf,
  student's `sigma -> 0`. `residuals(fit, type = "randomized_quantile")`
  already warned about this for gaussian and (as of the previous entry
  below) lognormal fits, but Gamma/Beta/student fits with the identical
  structure were silent. A 15-seed sweep found Gamma's `phi_gamma` running
  away past `1e6` (true 6) in 9/15 seeds and student's `sigma_student`
  collapsing below 0.1 (true 0.4) in 6/15 seeds under this structure;
  Poisson, swept the same way, showed no such collapse (it has no
  continuous dispersion parameter to degenerate, so it is deliberately
  **not** included, along with binomial, NB1/NB2, tweedie, and
  beta-binomial -- all discrete-pmf families bounded by probability 1
  rather than continuous densities that can diverge to infinity). Models
  that previously fit silently under this structure will now warn; the fit
  itself is unchanged, only the residuals-time diagnostic.
* **`gllvmTMB_conditional_residual_saturated` now also warns for lognormal
  fits (#1083).** The warning was gated to `family_id == 0L` (gaussian)
  even though gaussian and lognormal share one literal `sigma_eps` and are
  auto-suppressed identically at fit time
  (`any_sigma_eps <- any(family_id_vec %in% c(0L, 3L))`,
  `R/fit-multi.R:5177`) under a per-row diagonal random effect. The gate
  now matches that fit-time decision.
* **`deviance()` no longer returns a silent `NULL` on a `gllvmTMB_multi`
  fit (#1118).** With no method registered, `deviance()` fell through to
  `stats:::deviance.default`, which reaches for `object$deviance` and
  returns `NULL` without error -- the same shape as the `fitted()` defect
  fixed in #1114. `deviance.gllvmTMB_multi()` now returns
  `-2 * logLik(object)`, delegating through `logLik()` so it inherits that
  method's existing MAP-point disclosure warning on ridged
  (`aghq_ridge`-penalised) fits rather than re-deriving it.
* **Mixed-family fits with a dispersion family now have a valid Hessian and
  SEs (#1117).** Per-trait dispersion/shape parameter vectors
  (`log_phi_nbinom2`, `log_phi_nbinom1`, `log_phi_gamma`,
  `log_phi_tweedie` + `logit_p_tweedie`, `log_phi_beta`,
  `log_phi_betabinom`, `log_sigma_student` + `log_df_student`,
  `log_phi_truncnb2`, `log_sigma_lognormal_delta`, `log_phi_gamma_delta`)
  were previously gated WHOLE-VECTOR: mapped off only when the family was
  absent from every trait. In a mixed-family fit where the family was
  present on some traits but not others, the other traits' entries were
  free parameters the likelihood never reads — a mechanically singular
  Hessian (`pdHess = FALSE`), no valid `sdreport`/Wald/profile intervals,
  and phantom entries enumerated by `profile_targets()`/`confint()`. Each
  vector is now pinned per trait to the traits that actually use its
  family. Single-family fits are unaffected (byte-identical).

* **Convergence diagnostics on ridged fits now judge the objective the fit
  actually optimised (#1092).** `aghq_ridge` applies a loading penalty in R,
  outside the TMB objective, so `fit_health$max_gradient` previously reported
  the gradient of the *unpenalised* likelihood at the penalised optimum — a
  number that equals the missing ridge term (`|Lambda|/tau^2`) rather than
  ~0, making perfectly converged ridged fits read as unconverged. The
  reported gradient, `stationary_by_gradient`, `converged`, `sanity_multi()`
  and the AGHQ stop reason now evaluate the penalised objective; the new
  `fit_health$gradient_is_penalised` field discloses when this applies, and
  the raw likelihood gradient remains available via `fit$tmb_obj$gr()`.
  Unridged fits are unchanged. Relatedly, the ridge's reach is now pinned to
  the ordinary loading block `theta_rr_B` **only**: an accidental merge had
  briefly made it also penalise spatial latent loadings
  (`theta_rr_spde_lv`), contradicting the documented exemption for spatial
  terms — a regression test now proves spatial loadings carry no silent
  penalty.

* **Multinomial fits now warn at fit time when their contrast structure is
  degenerate.** The screen added this release (collapsed contrast variance,
  rail-correlated contrasts, or a collapsed spatial range) is now surfaced
  automatically, under the existing `gllvmTMBcontrol(warn_runaway = )`
  switch and with its own once-per-session slot, so it cannot suppress or be
  suppressed by the binomial runaway warning. Set `warn_runaway = FALSE` to
  silence both; `check_gllvmTMB()` and `gllvmTMB_diagnose()` are unaffected.
  Ordinal fits deliberately emit no such warning — that family's arms ship
  disarmed (see the calibration note below), so the row reports statistics
  without a verdict.

This development release adds an opt-in separation-screening and LA-MSPL lane
for complete single-trial Bernoulli GLLVMs. Ordinary ML remains unchanged and
is still the default.

## Changed

* **`check_gllvmTMB()`'s `loading_absolute_thresh` default raised from 6 to
  8.** Some binomial fits that previously reported `WARN` on
  the `binomial_prevalence_loading` row now report `PASS`; nothing that
  reported `PASS` before starts reporting `WARN`. The earlier default was
  calibrated on a pool whose true loading scale never reached the regime
  where this arm misfires. A pool built to cross `sigma_lambda in c(0.7,
  3.0)` (928 healthy / 272 degenerate binomial-probit fits) — `3.0` chosen
  to reproduce an `aghq_ridge` ridge-failure regime, not argued for
  realism — measured a 25% false-positive rate at the old threshold, all
  of it attributable to this one arm; raising the threshold to 8 lowers
  that rate to 15.52% while sensitivity on the same pool's degenerate fits
  falls only from 100.00% to 99.63% (one additional missed fit out of
  272). This is an improvement, not a fix: the arm remains measurably
  regime-dependent — false-positive rate 3.85% at a mild true loading
  scale versus 49.08% at a scale where `aghq_ridge = 2` is already known
  to struggle — so a fixed constant cannot be correct across
  every loading scale a fit may have. This is effect-size dependence, not
  the response-scale dependence #851/#855 otherwise describes: probit
  fixes the residual variance at 1, so there is no free response scale
  here to rescale against, and the class's usual per-fit device does not
  obviously transfer.
  `aghq_ridge = 2` reduces the problem (46.0% -> 13.5% false positives at
  that larger scale) but does not remove it.

## New

* **`screen_gllvmTMB()` now catches exact response-side dependencies
  among three or more traits (issue Ayumi-495 /
  `urbanisation_map#23`).** The pairwise duplicate/complement check only
  sees two-way exact relations; a `response_affine_rank` row (in `$design`)
  and a new `$response_dependencies` table now also flag one-hot/simplex
  blocks, most commonly a review-type, geographic-scope, or
  temporal-scope variable recorded as several dummy columns that sum to
  exactly 1 on every row, via an affine-rank check on the augmented
  response matrix. Certificates are recovered on a best-effort basis (not
  exhaustive minimal-subset discovery); the new `known_groups` argument
  lets you declare a set of trait names as a one-hot block or a
  nesting/containment chain for an exact, deterministic check instead.
  See the new "Exact response-side dependencies" section of
  `vignette("pre-fit-response-screening", package = "gllvmTMB")`.

* **New `ridge_path()`: a loading-ridge sensitivity sweep (issue
  Ayumi-495 / `urbanisation_map#23`).** Refits a model across a grid of
  `gllvmTMBcontrol(loading_ridge = tau)` scales and reports, per trait,
  how the largest loading and its communality move as the penalty
  weakens. `print()` classifies each trait as "interior (stabilises as
  penalty weakens)" or "penalty-determined (moves toward boundary)" using
  a documented slope rule on the last two finite-`tau` grid points. This
  is sensitivity evidence, not an identification certificate; `tau = Inf`
  (plain ML) can legitimately fail to converge for a pathological trait,
  and that failure is itself part of the diagnostic.

* **`fitted()` now works on the default `gllvmTMB_multi` fit (#25).**
  `fitted` was only registered as an S3 method for the `gllvmTMB_julia` and
  `gllvmTMB_va` engine classes, so `fitted(fit)` on an ordinary fit silently
  returned `NULL` rather than erroring or dispatching. `fitted.gllvmTMB_multi()`
  is a thin wrapper over `predict(object, newdata = NULL, type = )`, returning
  the same long data frame (default `type = "response"`, matching the
  `fitted()` convention; `predict()`'s own default remains `"link"`).

* **Exact randomized-quantile residuals now cover nine more families.**
  `residuals(fit, type = "randomized_quantile")` and
  `predictive_check(fit, type = "rq_qq")` compute exact family-CDF
  residuals for binomial (logit/probit/cloglog), lognormal, Gamma, Beta,
  betabinomial, Student-t, zero-truncated Poisson, zero-truncated NB2, and
  ordinal-probit rows, in addition to the existing Gaussian, Poisson, NB1,
  and NB2 support. Rows for tweedie, the delta/hurdle families
  (`delta_lognormal`, `delta_gamma`), and multinomial remain
  `status = "unsupported_family"`: tweedie has no closed-form CDF without a
  new dependency, the delta/hurdle families need a design decision for
  splitting the point mass at zero, and multinomial's categories are
  unordered so a randomized-quantile residual is undefined for it. See
  `?residuals.gllvmTMB_multi` for the full scope statement.

* **A `check_gllvmTMB()` row for multinomial K-1 contrast degeneracy.**
  `multinomial()` (fid 16) fits as K-1 baseline-category contrast
  pseudo-traits per response; `check_gllvmTMB()` now reports a
  `multinomial_contrast_degeneracy` row that screens those contrasts
  against each other for three failure modes generic loading diagnostics
  cannot see: one contrast's loading energy collapsing to ~0 (absolutely,
  or relative to its sibling contrasts), two contrasts of the same
  response loading almost perfectly on the same axis (evaluated only where
  the tier's rank is 2 or more, since rank-1 tiers reach that correlation
  on every healthy fit by construction), and a spatial field's practical
  range collapsing relative to the coordinate domain. This is a check-row
  addition only -- **no fit-time warning**, no new export, no behaviour
  change to any existing fit.

  Three screens ship armed at calibrated defaults: `multinomial_collapse_floor
  = 1e-10` (contrast variance collapse), `multinomial_rail_thresh =
  0.99` (two contrasts railed onto one axis), and
  `multinomial_range_collapse_thresh = 0.02` (spatial range collapse).
  `multinomial_collapse_rel_thresh` stays disarmed (`Inf`) -- untested.
  Measured against pre-registered labels (128 fits, 122 converged with a PD
  Hessian): the variance-collapse screen detected 6/7 labeled collapses
  **plus 7/7 on a later, entirely out-of-sample cell**; the contrast-rail
  screen detected 8/8 labeled rails, **plus four individually
  railed fits hidden inside a cell whose aggregate gate had passed**
  (refitting confirms |rho| = 1.00000, against controls at 0.49 and
  -0.15); the spatial-range screen detected 3/3. Zero false positives on 40 informative healthy fits, and
  the denominator is stated honestly: fits with no loading tier emit no row
  at all and cannot evidence specificity, so the rule-of-three bound is
  **about 7.5%, not a verified zero**. The contrast-rail screen is deliberately silent on rank-1
  tiers, where |rho| = 1 holds on every healthy fit by construction
  (verified 0/20 out-of-sample).

  The spatial-range screen was fixed before arming: it originally read the low-rank loading
  matrix `Lambda_spde`, which the engine reports only for
  `spatial_latent()`/`spatial_dep()` fits, so on `spatial_indep()` fits --
  exactly the ones it was built for -- it produced no row at all. It now
  branches on the engine route, taking the range from `log_tau_spde` on
  the diagonal route: rows emitted 0/20 to 20/20, detection 0/3 to 3/3,
  with 0/11 false positives on the same cell's healthy fits.

* **A `check_gllvmTMB()` row for ordinal-probit loading degeneracy** (fixes
  the coverage gap reported in #897, where a degenerate `ordinal_probit()`
  fit had no detector at all -- 239/239 unflagged where the binomial screen
  caught 272/272). A mechanism probe found no empirical support for
  cutpoint-underflow saturation across 24 measured degenerate fits
  (flat-row share exactly 0 throughout) -- that negative finding stands.
  The probe's third measurement, originally read as positive evidence for
  category-level quasi-complete separation (the same mechanism the
  binomial row already screens for), was later shown, on a larger 315-fit
  calibration, to fire on 86.3% of healthy fits and so does not
  discriminate; category-level separation remains the residual hypothesis,
  not a demonstrated one. The pathology's shape is a single trait's
  loading column running away while sibling traits stay near truth.
  `check_gllvmTMB()` now reports an
  `ordinal_liability_loading` row with two arms modeled directly on the
  binomial row: a trait's largest loading relative to the typical loading
  among the other ordinal traits, and the largest loading on the link
  (liability) scale, unit tiers only -- scale-free because the
  probit-liability residual variance is exactly 1 by the Wright/
  Falconer/Hadfield threshold convention. This is a check-row addition
  only -- **no fit-time warning**, no new export, no behaviour change to
  any existing fit.

  Both arms ship **DISARMED at `Inf`/`Inf`** -- the row still computes and
  reports its statistics, but neither threshold is armed by default.
  Calibration ran 315 fits across four pre-registered design arms, scored
  under the frozen pre-registration (sensitivity on the `degenerate` arm's
  `rel_frob > 10` fits; false positives measured across `healthy` +
  `transport` + `mixed` combined), and found **no threshold that clears
  the pre-registered target of 90% sensitivity with zero false alarms --
  and none can**: the healthy pool reaches a loading magnitude of 216.9
  while the degenerate arm starts at 13.5, so the classes are not
  separable on this statistic at all. At binomial's own threshold of 6,
  the absolute arm reaches 100% sensitivity but **39.2%** false positives
  and the relative arm 61.0% sensitivity at 28.6% false positives --
  *worse* than the 25% false-positive rate #897 reports for binomial
  itself, so borrowing binomial's threshold would have shipped a bigger
  problem than the one the issue complains about. The false alarms
  concentrate in designs mixing very different per-trait loading scales:
  an absolute liability-scale threshold cannot transport across
  heterogeneous trait scales, so a future screen needs a scale-invariant
  statistic rather than a better constant. Honest limits: no evidence at
  `n = 1600` (that arm was dropped for run time). What the campaign
  establishes: link saturation is refuted as the mechanism (solid);
  category-level separation, the residual hypothesis, is NOT demonstrated
  -- the evidence originally cited for it does not discriminate; and
  the threshold question is answered negatively with a stated path forward.

  Neither categorical screen changes what fitting itself does: `gllvmTMB()`
  warns exactly as before, and both rows appear only when you call
  `check_gllvmTMB()` on the fit.

* **Liability-scale phylogenetic heritability for categorical families**
  (this corrects a real defect: on a phylogeny-only `ordinal_probit()` or
  `multinomial()` fit, `extract_phylo_signal()` previously reported
  **`H2 = 1.0` for every trait and every contrast**. That number was the
  species-level-latent proportion and was arithmetically correct as such,
  but as a heritability it was silent nonsense -- the fixed liability
  residual never entered the denominator, so a phylogenetic signal that
  should read around 0.3-0.4 read as 1. If you have reported a categorical
  `H2` from this function, re-run it with `link_residual = "auto"`.)
  `extract_phylo_signal()` gains a `link_residual` argument. The default
  (`"none"`) keeps the historical species-level-latent denominator
  unchanged, so no existing non-categorical result moves;
  `link_residual = "auto"` adds each trait's fixed
  distribution-specific latent residual to the denominator, returning the
  conventional liability-scale phylogenetic heritability of Mizuno et al.
  (2025, *J. Evol. Biol.* 38:1699-1715, eq 4/18/19):
  `ordinal_probit()` reports per-trait `H2 = V_a / (V_a + 1)` and
  `multinomial()` reports per-*contrast*
  `H2 = V_a(k) / (V_a(k) + pi^2/3)`. Multinomial contrast heritabilities
  are baseline-referenced (the softmax link residual couples contrasts
  through the shared baseline category) and are reported one row per
  contrast, never collapsed to a scalar. An advisory now fires when a
  categorical fit is summarised with the default denominator, and
  `ci = TRUE` with `link_residual = "auto"` refuses with a typed error
  rather than returning uncalibrated intervals. Verified against an
  MCMCglmm `family = "ordinal"` comparator on a shared phylogenetic
  fixture.

* **A Species Distribution Models article collection.** The pkgdown site
  gains a dedicated navbar menu ordering the SDM material as a curriculum —
  the joint species distribution model guide, a new presence-only opener,
  and the three integrated-source articles. The new article, *Joint
  ecological intensity from opportunistic records*
  (`vignettes/articles/gbif-joint-intensity.Rmd`), fits a joint
  relative-intensity model to GBIF-style records alone through the ordinary
  `gllvmTMB()` call (Poisson counts, an effort offset, a named recording-bias
  covariate, and one `latent()` factor). It estimates relative ecological
  intensity only — no abundance, absolute occurrence, or detectability
  claim — and states the design assumption its bias term rests on.

* **A fifth SDM article: repeated survey visits.** *What do repeated survey
  visits add to an integrated model?*
  (`vignettes/articles/integrated-repeated-visits.Rmd`) shows visit-varying
  conditions entering the survey branch on the complementary-log-log scale,
  demonstrates that within-cell replication under varying conditions is what
  separates a poor visit from low intensity, and states the boundary with
  separate-detection occupancy models. The two-source article is renamed
  *Integrating opportunistic records with a designed survey* to keep the two
  subjects distinct.

* **A sixth SDM article: rare species and separation.** *When a rare
  species breaks the JSDM* (`vignettes/articles/rare-species-jsdm.Rmd`) is
  the species-facing door to the separation workflow: a heat specialist
  recorded only at the warmest sites, the `screen_gllvmTMB()` certificate,
  what ordinary ML does at that boundary, the finite opt-in experimental
  MSPL point with its fences, and a live demonstration that the loading
  ridge does not repair separation.

* **A four-lens editorial audit of the SDM collection.** Every article under
  the Species Distribution Models menu was audited for readability, claim
  discipline, statistical correctness, and figure integrity. Fixes include:
  the two-source and design articles' displayed equations now carry the
  per-species reporting level `rho_s` their code always fitted; the stale
  "more than two sources: not available" claims are corrected to point at
  `isdm_sources()`; health-check outcomes are stated after every
  `check_gllvmTMB()` chunk; `pd_hessian` and Fisher-z are glossed at first
  use; and figures gain alt text, equal-axis identity lines, and
  non-overlapping labels.

* **The LA-MSPL worked example is rewritten around its two failure modes.**
  *Rare items and runaway estimates in Paper × Items evidence synthesis*
  (`vignettes/articles/mspl-binary-jsdm.Rmd`, same URL) now grounds the
  example in an evidence-map-shaped corpus and demonstrates, on one dataset,
  that runaway loadings and fixed-design separation are different diseases
  with different matched remedies — the opt-in loading ridge for the first,
  opt-in MSPL for the second — including the negative result that the ridge
  does not repair separation. Claim boundaries (probit vs logit ridge
  regimes, AGHQ's large-n evidence, MSPL's refused inference surface) are
  stated in the article.

* **Complete-Bernoulli GLLVMs can opt in to LA-MSPL point estimation.** Set
  `estimator = "mspl"` to fit the experimental maximum softly penalised
  Laplace objective for one ordinary `latent(d = 1:2)` block with no free Psi,
  standalone `spatial_indep()`, or standalone `spatial_latent(d = 1:2)`, with
  a common logit, probit, or complementary-log-log link. `estimator = "ml"`
  remains the unchanged default, and a separation warning never switches
  estimators automatically. The admitted surface also requires a full-rank
  resolved fixed-effect design and all-zero offsets. The implementation follows
  the construction of Sterzinger and Kosmidis (2023,
  doi:10.1007/s11222-023-10217-3) for its fixed-effect
  Jeffreys component and extends it with rotation-invariant radial penalties
  for estimated GLLVM loadings and reference-scale spatial coordinates.
  At this development checkpoint, the compiled objective and point-estimation
  API are implemented, while frozen ordinary and spatial simulation promotion
  remains in progress. Likelihood
  comparison, standard errors, confidence intervals, profiles, and hypothesis
  tests fail closed. Missing responses, grouped binomial data, mixed families,
  rank above two, extra covariance tiers, VA/AGHQ/Julia MSPL, and general
  inference remain planned rather than advertised.

* **The loading MAP penalty now has the integration-neutral spelling
  `loading_ridge`.** It is an alias for `aghq_ridge`, not a new penalty, and
  preserves unpenalised Laplace fits unless named explicitly. Loading ridge and
  LA-MSPL are distinct estimators; supplying both is an error.

* **`screen_gllvmTMB()` can opt in to fixed-design separation certificates.**
  Use `screen_control(separation = "fixed")` to classify maximal
  coefficient-connected Bernoulli fixed-effect blocks as overlap, complete
  separation, or quasi-complete separation. The detector supports the logit,
  probit, and complementary log-log links, finite known offsets, shared
  coefficients, and structural-zero `Xcoef_fixed` constraints. It requires the
  optional `detectseparation` package. The default remains
  `separation = "none"` and does not load that package. This is a fixed-design
  diagnostic only: it does not certify finite latent loadings or covariance
  parameters, and it never selects a penalized estimator automatically.

## Fixed

* **`screen_gllvmTMB()`'s `known_groups` argument no longer misses a
  partial-order nesting declaration or a certified one-hot block in its
  unresolved-dependency count (reported by @Ayumi-495,
  `urbanisation_map#23`).** Two related defects in the `known_groups`
  feature shipped in #1123: (1) a group of three or more traits whose
  containment relations form a partial order rather than a single total
  chain -- for example a broad realm indicator ("water") containing two
  mutually incomparable narrower ones ("freshwater", "marine") --
  previously fell through the chain-only check (which tested only the
  declared order and its reverse) and silently PASSed
  `known_group_checked` instead of FAILing `known_nesting`; the check now
  tests every pairwise containment among the declared members and names
  every relation it finds. (2) `$response_dependencies`' `unresolved`
  affine-dependency count never subtracted the one-hot certificates a
  user declared via `known_groups`, so a correctly certified dependency
  could still be reported as "N further exact affine dependencies ...
  could not be automatically resolved". The count is now the RANK of the
  pooled certified null-vector span (automatic certificates + declared
  one-hot blocks), not a subtraction of row counts, so declaring the same
  dependency under two names -- or via two overlapping groups -- cannot
  under-report a genuinely unresolved dependency. A nesting/containment
  relation is an inequality, not an exact affine relation, and still
  contributes nothing toward `unresolved`. Also fixed in the same pass: a
  typo'd trait name in `known_groups` was silently accepted whenever the
  affine/known-group check itself was infeasible for the data (no unit
  column, non-Bernoulli rows, duplicate unit-trait rows, too few complete
  units); trait names are now validated before that feasibility check, so
  a typo always aborts.
* **`screen_gllvmTMB()`'s `known_groups` one-hot test was whole-group
  only and is now a bounded exhaustive subset search (#1154, reported by
  @Ayumi-495).** `known_groups = list(g = c("A", "B", "C", "D"))`, where
  `{A, B, C}` is a genuine one-hot block and `D` is an unrelated trait
  declared in the same group, previously reported `known_group_checked`
  PASS -- the same "declaring a slightly-too-large group weakens the
  verdict" shape as the nesting defect fixed just above, since the test
  was `all(abs(rowSums(Yg) - 1) < tol)` over the *whole* declared group.
  A declared group of `k <= 12` members now gets an exhaustive search
  over every subset of size 2 or more (at most `2^12 - 13 = 4083`
  row-sum checks, microseconds), and every MINIMAL one-hot subset found
  is reported as its own `known_one_hot_subset` certificate -- `A + B +
  C = 1` once, never also as a redundant larger superset -- and
  contributes to the `unresolved` affine-dependency count exactly like a
  whole-group `known_one_hot` certificate. `k > 12` is never silently
  skipped: the whole-group one-hot and pairwise nesting checks still
  run, but an explicit `known_group_subset_not_attempted` row records
  that the subset search itself was not attempted at that size, rather
  than folding into a silent PASS. A subset that sums to 1 only because
  every one of its members is constant is not certified (the same guard
  the whole-group check already had). Nesting was not affected: its
  pairwise scan already covers every pair within a declared group
  regardless of unrelated members, so it had no equivalent blindness.

* **`fit_health$boundary_flags` no longer flags the auto-Psi skip block's
  mapped-off `sd_B` placeholders as `near_zero_sd_B` (#25).** The same
  `skip_psi_b_t` pinning described in the `near_zero_psi_unit` fix below
  (single-trial Bernoulli traits, and every multinomial contrast
  pseudo-trait, pinned to `sd_B = 1e-6` and mapped off) was also read raw
  by `.gllvmTMB_boundary_flags()`, which had no `diag_B_skip` filter of its
  own, so it unconditionally flagged the pinned placeholder. A default
  auto-skip fit and its explicit `latent(..., unique = FALSE)` mirror could
  therefore disagree on `boundary_flags` for an otherwise identical model.
  Both readers now share one helper, `.gllvmTMB_estimable_components()`,
  which drops the mapped-off entries before either screen runs; a genuine
  collapse among the remaining, estimable traits is still caught. This is a
  **behaviour change**: fits with a mapped-off Psi trait that previously
  carried a spurious `near_zero_sd_B` flag no longer do.

* **`simulate()` now draws from each row's true family instead of silently
  substituting a Gaussian-on-link-scale number for nine families, and
  multi-trial `binomial()` responses are drawn at the correct trial count.**
  `.draw_y_per_family()` previously fell through to a single shared branch
  for any family it did not explicitly recognise, so tweedie, Beta,
  betabinomial, Student-t, truncated Poisson, truncated NB2,
  `delta_lognormal`, `delta_gamma`, and ordinal-probit rows were redrawn as
  plain Gaussian noise on the link scale — a plausible-looking but wrong
  number, not an error. `simulate()`, `predictive_check()`'s simulation-based
  plot types (`stat_grouped`, `dens_overlay`), and anything built on
  `.gllvmTMB_predictive_draws()` (bootstrap/coverage helpers included) now
  draw correctly for 16 of these — every family except tweedie, which has no
  exact draw without a new dependency and now returns `NA` with a per-call
  warning rather than the previous wrong-distribution substitute. Multinomial
  rows draw a single grouped categorical outcome per observation rather than
  an independent draw per contrast row. Binomial rows previously ignored
  trial count and drew Bernoulli regardless of `cbind(success, failure)` /
  `weights = n_trials`; they now draw `rbinom()` at the row's actual
  `n_trials`.

* **`check_gllvmTMB()`'s `near_zero_psi_unit` screen no longer flags traits
  the auto-Psi skip block deliberately pinned off.** `R/fit-multi.R`'s
  `skip_psi_b_t` block maps a trait's between-unit `Psi` off (single-trial
  Bernoulli, and every multinomial contrast pseudo-trait) by pinning
  `theta_diag_B` at `log(1e-6)`, but `src/gllvmTMB.cpp` still `REPORT`s
  `sd_B` for every trait including the pinned ones, so the pinned `1e-6`
  entry always cleared both the absolute (`psi_thresh = 1e-4`) and relative
  (`psi_rel_thresh`) collapse thresholds. This was a structural false
  positive that predates the Design 123 arc above: `check_gllvmTMB()` WARNed
  `near_zero_psi_unit` on every fit with a single-trial-Bernoulli or
  multinomial trait sharing a `latent()` term with a free partner trait,
  regardless of whether the free trait's Psi was healthy. The screen now
  drops pinned entries (via `tmb_data$diag_B_skip`) before evaluating the
  unit-level psi row; a genuine collapse among the remaining free traits is
  still caught.

* **`multinomial()` structured-term admission is now fail-closed (Slice 0,
  Design 108/123).** Several deferred keywords previously desugared
  (`R/brms-sugar.R`) onto the same internal engine flag as an admitted
  keyword and silently reached an untested categorical path instead of
  erroring: `dep()` at the unit tier, `phylo_dep()`, `phylo_indep()` /
  `phylo_unique()` (standalone), `animal_latent()`, single-name
  `kernel_*()`, and `phylo_scalar()` / `animal_scalar()`. Every one of these
  now aborts, as the documentation always said they should. **If you fitted
  a `multinomial()` trait combined with any of the keywords above, that fit
  ran on an unvalidated structured-term path and should be re-checked** —
  the currently admitted set is unchanged: fixed effects, an ordinary shared
  `latent(0 + trait | unit, d = k)` ordination, and intercept-only
  `phylo_latent()` (default `unique = FALSE`; it emits no Psi companion at
  all). A `mi()` predictor term combined with a multinomial trait, previously
  invisible to the admission scan due to definition order, now also aborts.
  A follow-up adversarial review found the fence itself was not yet
  load-bearing everywhere: augmented (intercept + slope) `latent()` /
  `phylo_latent()` random regressions, `phylo_latent(unique = TRUE)` (a free
  phylogenetic Psi, never admitted, but the fence's first pass wrongly
  labelled it admitted), and `meta_V()` / `equalto()` (no established route
  on a categorical-contrast pseudo-trait) are now all explicitly blocked,
  with a shared classed condition (`gllvmTMB_multinomial_structured_not_admitted`)
  on every path.

* **The `multinomial()` structured-term surface now admits a bounded set of among-category and grouping
  structures, each gated on a signed, pre-registered recovery campaign
  rather than construction alone.** Every admission below is enforced by
  the same fail-closed classifier (`R/multinomial-fence.R`); anything not
  named below still aborts typed
  (`gllvmTMB_multinomial_structured_not_admitted`). The full per-cell table
  and supporting evidence are available in the
  [package repository](https://github.com/itchyshin/gllvmTMB/blob/main/docs/design/123-multinomial-structured-surface.md).

  **Admitted:** the phylogenetic/relatedness surface -- intercept-only
  `phylo_latent()`/`animal_latent()`/single-name `kernel_latent()`
  (loadings-only), `phylo_dep()`/`animal_dep()`/`kernel_dep()` (full
  unstructured `V`, the IDENTICAL parameterisation as
  `phylo_latent(d = K - 1)`), and `phylo_indep()`/`animal_indep()`/
  `kernel_indep()` (diagonal `V`); the spatial (SPDE) surface --
  `spatial_latent()`, `spatial_indep()`, and `spatial_dep()` (verified
  identical to `spatial_latent(d = n_traits)`); a generic `(1 | group)`
  random intercept (baseline-vs-rest semantics, `sigma_re`
  reference-category-specific); and the non-phylogenetic `cluster`/
  `cluster2` diagonal tier, `indep(0 + trait | g)`.

  **The honest evidence, not softened:** on the phylogenetic surface, the
  ONE-CATEGORICAL-DRAW-PER-SPECIES recovery gate **FAILED** for both the
  loadings-only route (rail rate 8/20, exceeding the 6/20
  threshold, identically for `animal_latent()`/`kernel_latent()` by proven
  engine identity to `phylo_latent()`) and the covariance-mode comparison
  (`phylo_dep()` rails 8/20; `phylo_indep()`'s corrected diagonal-truth
  rerun shows larger contrast variances recover fine, median ratio 0.78,
  17/20 in band, but smaller ones collapse, median ratio 0.24, 9/20 --
  **7 of those 20 seeds collapse the smaller contrast variance to
  numerical zero (≤1e-9)**, each with `convergence = 0` AND a PD Hessian,
  and no runtime detector currently flags it (`R/diagnose.R`'s degeneracy
  gate is currently family_id == 1-only) -- and the planted-zero
  check FAILS -- a full-`V` `phylo_latent()` refit on
  diagonal-truth data rails to median |rho| = 1.0). A pre-registered
  **replication rescue PASSED**: five categorical draws per species (`n_sp
  = 300`, `n_rep = 5`) recovers V with rail rate 4/20, median rho 0.680
  among the 16 NON-RAILED seeds (0.696 among all 20 conv+PD seeds --
  both bands, true 0.6), SD ratios 0.89/0.85 -- **one categorical draw per
  species does not identify V; five draws per species does.** This rescue
  transfers exactly to `phylo_dep()` (the identical parameterisation) but
  has NOT been tested for the diagonal-`V` mode (`phylo_indep()`). The
  spatial kappa/tau gate, by contrast, **PASSED all three cells** (median
  practical-range ratios 1.75 / 1.12 / 1.75 among the 14 conv+PD seeds per
  cell, band 0.33-3.0; rails 0, 3, 0 of those 14 against the frozen
  threshold, restated in its pre-registered form: >6/20; 6/20 seeds were
  non-PD per cell, excluded from the ratio band). Per-seed dispersion is
  wider than the median suggests: 4 of the 14 PD seeds fall outside
  [0.33, 3.0] for `latent()`/`dep()` (up to a 4.56 ratio), and
  `spatial_indep()` collapses the range in **6 of all 20 seeds** (ratios
  down to 7e-5): 3 of those 6 are PD -- the rails counted under the frozen
  criteria, at ratios 2.3e-4 to 3.4e-4 -- and the other 3 sit among the
  6/20 non-PD exclusions. A collapsed field can pass the Hessian check,
  the same pattern as the phylogenetic surface's zero-collapse above. **The group-intercept gate ((1 | group)
  ONLY) also PASSED**: 20/20 converged with a PD Hessian, median
  `sigma_re` ratio 0.947, range [0.60, 1.51]. **This PASSED verdict does
  NOT extend to the cluster/cluster2 diagonal tier** -- the s4 campaign
  fit `re_int` exclusively; `cluster`/`cluster2` are admitted with
  construction-level evidence only (the fit constructs, `extract_Sigma()`
  returns a well-formed diagonal), and their recovery axis remains OPEN
  (a correction to an earlier draft of this entry, which wrongly implied
  the same PASSED verdict covered both).

  **Refused, not merely deferred:** `phylo_scalar()`/`animal_scalar()`/
  `kernel_scalar()`/`spatial_scalar()` and `common = TRUE` on the cluster/
  cluster2 tier -- a single shared level across the `K-1` contrasts has no
  interpretable null on the `(I+J)` contrast geometry. Null-DGP evidence:
  on `V_true = 0` data, `phylo_indep()` correctly recovers near-zero
  variance in 5/5 seeds, but `phylo_dep()`'s `rho_hat` rails toward `+-1`
  in 4/5 seeds despite a PD Hessian.

  **Behaviour changes:** a `(1 | group)` or cluster/cluster2 `indep()` term
  whose grouping factor covers exactly one categorical observation per
  level now aborts typed (`gllvmTMB_multinomial_olre_not_admitted`) -- it
  is an observation-level random effect in disguise, unidentifiable
  because the softmax latent scale is fixed. `meta_V()`/`equalto()`
  (known-sampling-covariance) remains fail-closed for `multinomial()`
  traits -- confirmed Gaussian-only, no established route on a
  categorical-contrast pseudo-trait. `cluster2` co-admission alongside
  `cluster` was a maintainer decision (2026-08-16): `use_diag_species` and
  `use_diag_cluster2` are literally identical engine math on two different
  grouping columns.

# gllvmTMB 0.6.0

This release focuses on multivariate stacked-trait models fitted through the
R/TMB engine. Models are fitted by **Laplace approximation by default**; an
opt-in scalar variational research route is also available. The optional Julia
bridge remains experimental and is not required for the main workflow.

## Changed

* **Integrated models now take any number of named sources, declared with
  `isdm_sources()` (experimental).** A portal stream, digitised literature
  records, checklists, and a structured survey can each be a named source with
  its own observation law, all sharing one ecological process:
  `family = isdm_sources(gbif = poisson(), literature = poisson(), survey =
  binomial("cloglog"))`, with an `isdm_source` column in the data naming each
  row's source. Two laws are admitted — a Poisson count stream and a
  complementary-log-log detection stream — because both observe a thinning of
  the same shared intensity; that argument holds arm by arm, so it does not
  weaken as sources are added. Everything the two-source route refused stays
  refused: logit or probit detection, dispersion-carrying families, `weights`,
  multi-trial rows, and any trait not observed by every declared source. The
  existing two-source form (`list(gbif = ..., survey_pa = ...)`) keeps working
  unchanged and gives identical fits — it is now the two-source case of the
  same rule. A worked example, *Integrating three data sources at once:
  portal, atlas, and survey*, fits a three-source model end to end through the
  declared route. Everything reported remains relative intensity, and the
  interface remains experimental.

* **Integrated two-source models can now be fitted through `gllvmTMB()`
  itself (experimental).** Opportunistic presence-only records and a
  structured detection/non-detection survey of the same species can enter one
  likelihood, sharing an ecological linear predictor while each source keeps
  its own observation model. There is no separate function for this: supply
  `family = list(gbif = poisson(), survey_pa = binomial("cloglog"))` with
  `attr(family, "family_var") <- "isdm_family"`, a `source` column, and a
  matching `isdm_family` column. This is the one case where the response
  family may vary *within* a trait rather than only between traits, and it is
  admitted because the cloglog link makes a detection observation consistent
  with the same underlying intensity that generates the counts. An `offset()`
  is admitted on that arm as a known change-of-support term. Anything short of
  that exact contract still gets the ordinary one-family-per-trait error, and
  Poisson-log mixed with binomial-logit or -probit remains refused.

  **In:** the route is reachable, documented, and contract-tested. Two
  articles cover it: *Integrating opportunistic records with a repeated
  survey* fits and renders through the public route, and *How big does an
  integrated survey design need to be?* reads a known-truth design curve to
  ask whether a design is large enough before you fit at all. **Partial:** everything reported is relative intensity —
  presence-only data cannot identify absolute abundance, occupancy, or
  detectability, and none are estimated. Source-specific spatial structure is
  only weakly identified on small designs; treat a portal-only field as a
  nuisance adjustment unless the design is large. Estimator accuracy at the
  advertised scope is not certified, and the spatial arm in particular rests
  on development experience rather than a cleared recovery gate. **Not
  included in this legacy two-source spelling:** declarations with more than
  two sources; use the experimental `isdm_sources()` route described above.
  Calibrated intervals and weighted joint likelihoods remain unavailable on
  either spelling. Expect the interface to change.

* **The exact-aa confirmation completed 44,800 production fits and returned
  aggregate HOLD.** Gaussian `indep()`, Gaussian `dep()`,
  Poisson-log rank-1 `latent(unique = TRUE)`, and Binomial(10)-logit rank-1
  `latent(unique = TRUE)` passed their prespecified small/large core
  point-estimation gates. Gaussian latent and NB2 latent remained
  characterization-only. This does not establish a package-wide dependable
  core: the full eligible cell set was incomplete, every campaign contained
  failed cells, and the observable terminal-status detector identified only
  19 of 80 catastrophic truth errors. The result supports narrow tested-regime
  point-estimation statements only; it does not certify intervals, structured
  sources, slopes, mixed families, alternative integration engines, or
  reliable silent-failure detection. At that checkpoint the package remained
  version 0.6.0 while this evidence and the pre-0.7 issue backlog were reconciled.

* **A fit without standard errors no longer returns a silent all-`NA` answer.**
  When a model is fitted with `gllvmTMBcontrol(se = FALSE)`, there is no
  `sd_report`, so a Wald interval has nothing to be built from. `confint()`
  used to return a matrix of `NA` bounds with no error and no warning — a
  non-answer that looks like an answer, and that flows onward into tables and
  plots with nothing marking it.

  `confint(method = "wald")` now **raises a typed error**
  (`gllvmTMB_confint_no_sdreport`) naming both remedies:
  `fit <- standard_errors(fit)`, or `method = "profile"`, which does not need
  standard errors. This covers both Wald routes — the fixed-effects path and
  the variance-component target path (`parm = "sigma_eps"` and friends). The
  extractor-style consumers `getREsd()`, `getLV(se = TRUE)` and
  `predict(se.fit = TRUE)` already behaved this way.

  **The other way to have no usable standard errors is also covered.** A fit
  whose Hessian is not positive-definite *has* an `sd_report`, but its standard
  errors come back non-finite — and those used to print as a wall of bare `NaN`.
  `summary()` now says so, and `confint()` aborts
  (`gllvmTMB_confint_nonfinite_se`). The advice deliberately differs: this is a
  property of the fit, so `standard_errors()` cannot help and the message points
  at `gllvmTMB_diagnose()` and `method = "profile"` instead.

  **A single `NA` is left alone.** A coefficient fixed via `Xcoef_fixed` has no
  standard error, and `NA` is the right answer there — only an *entirely*
  non-finite set is treated as the pathology.

  **`summary()` deliberately still works.** Fitting fast and reading point
  estimates is a legitimate workflow, so `summary()` prints as before — but it
  now says *why* the `Std.Err` column is empty instead of leaving a column of
  bare `NA`s to be read as a computed result. `extract_cutpoints()` reports the
  same way for its `tau_se` column.

  This is a deliberate behaviour change, made rather than staged: the package
  is pre-1.0 and experimental, so no released code depends on the old return,
  and anything that did would have been depending on a wrong answer.

## New

* **`gllvmTMBcontrol(integration = "va")` now admits all 18 scalar family/link cells and defaults to seven-node Gauss-Hermite evaluation.** Each cell passed an independent arithmetic, compiled, and light-fit gate before H = 7 and automatic GH routing were promoted; analytic cells retain exact fast paths, explicit JJ remains available only for binomial-logit comparisons, and multinomial or other non-scalar architectures remain excluded. The preregistered 36,000-fit confirmation is complete: only the Poisson-log q = 5 cell passed the overall point route, while 24 of 36 family-by-rank cells failed and 11 were inconclusive. Against the campaign's cell-specific criteria, fixed-effect VA-Wald outcomes were 20 pass / 16 fail, while latent posterior-SD outcomes were 15 pass / 20 fail / 1 inconclusive. These are campaign outcomes, not public calibration certificates: `vcov()` and `confint()` remain labelled `calibrated = FALSE`, `getLV(se = TRUE)` remains a variational posterior SD rather than a frequentist standard error, and Laplace remains the package default. Both campaign stages ran on Totoro, so this is not cross-platform confirmation.

* **`vcov()` and `coef()` now work on multi-trait fits.** `coef(fit)` returns
  the named fixed-effect estimates and `vcov(fit)` their covariance, taken from
  the fit's `sdreport()`. Both were previously registered only for the
  variational `gllvmTMB_va` class — where `coef()` deliberately refuses and
  `vcov()` is now restricted to uncalibrated fixed-effect VA-Wald inference —
  so calling either on an ordinary fit raised "no applicable method", *despite
  the documentation saying otherwise*.

  `coef()` works on any fit, including one made with `se = FALSE`: point
  estimates do not depend on `sdreport()`. `vcov()` does, and raises the same
  typed conditions `confint()` does when it is missing or non-finite, so a
  caller that handles one handles the other. Rows and columns for coefficients
  held fixed via `Xcoef_fixed` are `NA` — a parameter that was not estimated has
  no sampling covariance.

* **`standard_errors()` computes standard errors after fitting.** Fitting with
  `gllvmTMBcontrol(se = FALSE)` skips the TMB `sdreport()` and is meaningfully
  faster, but it used to be a one-way door: the only route to standard errors
  afterwards was to fit the model again. `fit <- standard_errors(fit)` now
  computes them on demand from the fitted object.

  The result is the fit-time calculation deferred, not a different one — the
  same single `sdreport()` call on the same converged parameter vector,
  verified bit-exact (`tolerance = 0`) against a fit made with `se = TRUE`.
  Every existing consumer — `summary()`, `getLV()`, `getREsd()`,
  `confint(method = "wald")` — then works on the returned object.

  Note the R semantics: the fit is **returned**, not modified in place. Assign
  the result, or the standard errors are discarded.

  **Same-session only.** A TMB ADFun holds external pointers that do not
  survive `saveRDS()` or a new R session, so this cannot revive a saved fit.
  That limitation is shared by every part of the package that reuses the fitted
  TMB object; what is new is that this function says so with a clear, typed
  error instead of failing obscurely. This adds no new inference and changes no
  likelihood, parameterisation, or honesty caveat — Wald standard errors carry
  exactly the caveats they carried before.

* **Spatial mesh, CRS, and range-plot helpers were substantially rewritten
  within gllvmTMB.** The retained implementation descends from earlier
  GPL-3 `sdmTMB` helpers and keeps that attribution in `inst/COPYRIGHTS`.
  `make_mesh()` returns a `gllvmTMBmesh` built through
  fmesher's public mesh, finite-element, and basis APIs, while valid legacy
  `sdmTMBmesh` objects receive a temporary lifecycle warning and conversion.
  `plot_anisotropy()` and `plot_anisotropy2()` now show the fitted isotropic
  practical range, `sqrt(8) / kappa`, for native gllvmTMB spatial fits. Equal
  axes are explicitly the model assumption `H = I`; gllvmTMB does not estimate
  directional anisotropy. Delta and spatiotemporal states remain unsupported.
  This changes no TMB likelihood or spatial covariance parameterisation.
  The mesh/plotting helpers themselves are covered by focused tests; broader
  spatial-family evidence remains partial; directional anisotropy,
  delta/spatiotemporal fields, barriers, and new spatial likelihoods are
  rejected here.

* **`offset()` now works, for count responses.** `offset(log(trap_nights))`
  in a Poisson or negative-binomial model is the standard way to model a rate
  rather than a raw count, and until now gllvmTMB rejected it. Both closest
  comparators offer offsets, so this was a gap rather than a rough edge — and
  for counts there is no workaround, since an effort adjustment cannot be
  folded into the response the way a Gaussian one can be centred by hand.

  **It is deliberately restricted to count families** — `poisson()`,
  `nbinom1()`, `nbinom2()`, `truncated_poisson()`, `truncated_nbinom2()`.
  An offset is a multiplicative rate adjustment on the log link; under
  `gaussian()` it would be an unexplained mean shift and under `binomial()`
  a fixed shift in log-odds, neither of which is what the term is for. In a
  stacked model the check is per trait, so the refusal says which one:

  ```
  offsets are supported for count families (poisson, nbinom) only;
  trait `t2` uses `gaussian`.
  ```

  This is the advantage of a mixed-family design rather than a cost of one.
  A single-family package can only recycle one offset across every response.

  **A zero offset is allowed everywhere and does nothing**, because zero on
  the log scale is a multiplier of one. That is how a mixed-family model
  gives an offset to its count traits and not the rest — set the offset
  column to `0` on the other rows. In wide format, `offset(w)` applies one
  unit-level column to every trait, while `offset(e1, e2)` gives one column
  per trait in `traits()` order.

  The offset also reaches `simulate()`, `bootstrap_Sigma()`,
  `coverage_study()`, and `predict(newdata = )` — all of which rebuild the
  linear predictor themselves and would otherwise have used a model you did
  not fit. `predict(newdata = )` needs the offset variable present in
  `newdata` and says so if it is missing. `engine = "julia"` has no offset in
  its predictor and refuses the term rather than dropping it.

  Offsets inside an `lv = ~ ...` sub-formula, or inside an `impute` / `mi()`
  covariate formula, are still not supported.

* **A loading penalty is available for fits that run away, via
  `gllvmTMBcontrol(aghq_ridge = tau)`.** Binomial fits at small sample sizes can
  drive one trait's loading to an absurd value while reporting every
  conventional sign of health — `convergence = 0` and a positive-definite
  Hessian — because quasi-complete separation makes that solution the genuine
  maximum of the likelihood. A Gaussian ridge on the loadings adds curvature
  where the likelihood is flat and removes the runaway: measured at **47% of
  fits down to 0%** at n = 100, and on one reproduction fit it takes the largest
  implied loading norm from 979.1 to 3.35.

  On the default Laplace route the penalty is **opt-in and never applied unless
  you name it**, so no existing Laplace fit changes. AGHQ is itself opt-in; once
  AGHQ is enabled, its default is the penalised `tau = 2` MAP route unless
  `aghq_ridge = Inf` requests an unpenalised fit. `tau` is the prior standard
  deviation on each free loading, and
  its scale is set by the model rather than tuned: the latent scores are
  standard normal by identification, so a loading is the trait's latent standard
  deviation in link units, making `tau = 2` weakly informative. Its influence
  also vanishes as the sample grows, because a fixed penalty contributes a
  constant against a log-likelihood growing with n. The penalty is
  rotation-invariant.

  Two costs, stated plainly. A penalised fit is a **maximum-a-posteriori point,
  not a maximum-likelihood estimate**, so `logLik()`, `AIC()` and `BIC()` no
  longer describe it — set `aghq_ridge = Inf` and refit every model being
  compared if you need likelihood-based comparison. And the penalty currently
  covers the unit-tier loadings only. `check_gllvmTMB()` now names this remedy
  when it reports a runaway loading.

  `aghq_ridge = "auto"` adds a narrower **experimental, opt-in** scale-aware
  route for pure single-trial Bernoulli models with one ordinary unit-tier
  `latent()` block. It first runs an unpenalised 9-node multi-start AGHQ pilot,
  then uses
  `tau = min(6, max(1, ||Lambda_pilot||_F / sqrt(p q)))`. A plain Laplace fit is
  never used as the scale yardstick. If that pilot or the scale-aware final fit
  is unusable, the function returns an independently started `tau = 2` fit and
  records the reason in `fit$aghq$ridge_auto`; it does not silently claim that
  auto-selection succeeded. Both pilot and returned AGHQ fits use the fixed
  9-node multi-start rule evaluated for failure/runaway avoidance in this
  Bernoulli grid; this is not interval calibration or general estimator
  certification. Conflicting `aghq` or `aghq_multistart` controls
  are replaced with a warning.

  This scope is supported as a **runaway/failure-avoidance** capability, not as
  a general accuracy improvement. In the 600-replicate evaluation,
  the auto fit was usable in 135 replicates. A transparent auto-when-usable,
  otherwise-`tau = 2` policy did not increase per-cell failure or runaway rates
  and stayed within the preregistered +0.02 loading-error non-inferiority margin,
  but its six-cell macro-mean loading-error difference was +0.00282 (slightly
  worse).
  Caps 5, 6, and 8 were indistinguishable for fresh valid pilots; cap 6 is the
  smallest candidate supported by the stored wider-range rescore. Other
  families, covariance tiers, and likelihood-based model comparison remain
  outside this claim. The measured grid used logit, `p = 6`, `q = 2`, and
  `n = 100`, `400`, or `1600`; other links and dimensions are explicit
  extrapolations, not covered accuracy claims. The package default stays
  `tau = 2`.

* **Adaptive quadrature (`gllvmTMBcontrol(aghq = k)`) now tries two starting
  points and keeps the better fit.** It previously ran from a single start — the
  Laplace optimum — on the grounds that without a penalty there is nothing to
  choose between two starts. That holds for two *starting points*; it does not
  hold for two *converged fits*, which can simply be compared. It matters
  because the Laplace optimum is sometimes itself a runaway, and quadrature then
  inherits it: measured over 40 binomial fits at n = 100, sixteen ran away
  catastrophically, and on **all sixteen** the second start reached a strictly
  better objective — by 1.1 to 12.9 in negative log-likelihood — and a far more
  plausible loading matrix. Catastrophic fits fell from **16 in 40 to 1 in 40**.

  The second start is data-driven and uses no knowledge of the truth; the cost
  is one extra adaptation run. `aghq_multistart = FALSE` restores the previous
  single-start behaviour exactly. Note that this switch was documented but
  **did not previously take effect**, because it was not among the arguments
  `gllvmTMBcontrol()` accepted.

* **Quadrature fits can now report convergence at realistic sample sizes, and
  every stop says why.** The convergence test compared the gradient against a
  fixed threshold. Because a likelihood's gradient grows with the amount of
  data, that threshold became unreachable as the sample grew: no fit at n = 400
  or n = 1600 could be certified as converged, in any family tried — including
  cases where the quadrature had landed on precisely the point the Laplace fit
  reported as converged. The test now also accepts a **relative** gradient
  (`aghq_grad_tol_rel`). This changes the verdict, not the estimate: fits are
  identical either way.

  Every stopping condition now reports its gradient, including the one that
  previously reported none, so a genuine stall can be distinguished from a near
  miss. Read `fit$aghq$converged` for the verdict — **not**
  `fit$opt$convergence`, which on this path records the optimiser's per-pass
  iteration cap and therefore reports a limit even on a healthy fit. `fit$aghq`
  also now carries `grad_max`, `grad_rel`, and how many starts were run.

* `getLV()` gains an `se = TRUE` argument that returns the standard error of
  every unit-level (or within-unit) latent score, alongside the scores, as
  `list(scores, se)`. The default `se = FALSE` is unchanged (a bare matrix).
  SEs come from the fitted model's TMB `sdreport()` random-effect block and
  were cross-checked against an independent joint-precision-inversion route
  to machine precision. Requires `rotate = "none"`; predictor-informed
  `latent(..., lv = ~ x)` fits and `engine = "julia"` bridge fits are not
  yet supported and raise an informative error.
* `gllvmTMB()` now accepts both canonical long data and wide data through a
  `traits(...)` left-hand side. The two forms use the same fitting engine.
* Random slopes accept the **`||` uncorrelated coupling**: `mode(1 + x || g)`
  fits the intercept and slope with no intercept-slope covariance (equivalently
  `mode(1 | g) + mode(0 + x | g)`), alongside the correlated single-bar
  `mode(1 + x | g)`. Available for `phylo_indep`/`animal_indep`/`kernel_indep`
  (per-trait diagonal), `phylo_dep`/`animal_dep`/`kernel_dep` (block
  `Sigma_int (+) Sigma_slope`), and the source-tier `phylo_latent`/`animal_latent`/
  `spatial_latent` (which were already the uncorrelated form).
* Dense-kernel random slopes: `kernel_indep(1 + x | g, K = K)` and
  `kernel_dep(1 + x | g, K = K)` (and their `||` forms) fit a random regression on
  a supplied dense kernel `K`, byte-equivalent to the phylogenetic path with
  `vcv = K`.
* Random-slope routes are runtime-permitted for **lognormal** and **Student-t**
  responses. This is fit admission only:
  direct route-specific recovery and inference evidence are not yet covered, so
  this release makes no scientific-validation claim for those combinations.
* New **`multinomial()`** response family for an *unordered* categorical response
  with three or more categories (baseline-category logit / softmax). It recovers the
  per-category intercepts and slopes as contrasts against a reference category, and
  `predict(type = "response")` returns per-category probabilities. Use
  `multinomial(baseline = ...)` to choose the reference category. The validation
  boundary is explicit: **fixed-effect point recovery is validated** — no
  detectable bias (|bias| ≤ 0.02 per coefficient across a 500-seed calibration,
  with recovery asserted on a 20-seed aggregate at `K = 3` and `K = 4` rather
  than any single fit) — and that is a statement about the estimates, not about
  their intervals. The two covariance routes — a single `phylo_latent()` term,
  and the narrow ordinary shared-`latent()` cross-family route — are
  **only partially validated**, meaning
  they fit and report but their recovery has not been certified. The latter reports the nominal
  trait as its `K - 1` baseline-contrast block rather than inventing one scalar
  categorical correlation; it permits one multinomial trait per fit and rejects
  unsupported tiers before TMB construction. Multiple multinomial traits,
  augmented slopes, explicit multinomial `unique()`/`indep()`, and unlisted
  source tiers remain blocked. A two-category response is
  `binomial(link = "logit")`. For
  *ordered* categories use `ordinal_probit()`. See the *Unordered categories with
  `multinomial()`* article for a worked diet-guild example.
* **`phylo_latent()` on a `multinomial()` trait (partially validated)** reports the
  `(K-1) x (K-1)` among-category phylogenetic covariance V (how the category
  liabilities coevolve) via
  `extract_Sigma(fit, level = "phy", part = "shared", link_residual = "none")`.
  The default total/`"auto"` extraction instead reports V plus the fixed softmax
  residual `(pi^2/6)(I + J)`. Two honest caveats:
  recovery of V is **data-hungry** (it needs per-species replication or large N; a
  single categorical draw per species is weakly informative, so one-per-species point
  estimates are high-variance and can reach the +/-1 boundary), and V is on the
  baseline-**contrast** scale, so a diagonal V is not independence -- the null contrast
  covariance is `(I + J)`-structured (equal diagonal, equal off-diagonal; the
  observation-scale link residual is applied as `(pi^2/6)(I + J)` -- the softmax
  analog of binomial's `pi^2/3`). Treat this phylogenetic V route as
  recovery-oriented and data-hungry, not universally validated.
* For the admitted cross-family nominal route (partially validated), ordinary
  `latent()` keeps its default diagonal companion but the current engine maps
  off multinomial-contrast `Psi`. That variance is not identified with one
  categorical draw per unit; replication can identify it in principle, but the
  current conservative implementation still suppresses it. Explicitly adding
  `unique()` or `indep()` for those contrasts remains fail-closed. Point
  extraction and target-specific
  Wald/bootstrap interval plumbing exist, but their repeated-sampling
  calibration is not covered. Nonlinear profile intervals are withdrawn.
* `extract_cross_correlations()` now restricts `level` to the ordinary unit tier
  for **every** method. Previously only `method = "profile"` enforced this, so
  `level = "unit_obs"`, `"phy"`, or `"spatial"` combined with `method = "point"`,
  `"wald"`, or `"bootstrap"` were reachable. Those combinations now raise a typed
  error. This is a deliberate reduction rather than a regression: the estimand for
  a source-tier cross-family correlation was never validated on those paths, and
  returning an uncalibrated number was worse than refusing. Use
  `extract_Sigma()` for source-tier covariance.
* **Known limitation — random-slope covariance is not calibrated when each
  cluster carries little information.** This is a limitation of the *data
  regime*, not of one keyword: it applies to any random-slope covariance fitted
  on **single-trial binary responses with few observations per grouping level**,
  and it affects both the current `phylo_indep()` / `animal_indep()` /
  `spatial_indep()` slope forms and the soft-deprecated `*_unique()` forms.
  Measured on a phylogenetic slope fit with a logit link (60 species, 4
  replicates, 3 traits — 12 single-Bernoulli observations per species), the
  **whole 2x2 slope covariance is over-estimated**, not just its slope entry:

  | target | true | relative error |
  |---|---|---|
  | intercept variance | 0.40 | **0.82** |
  | slope variance | 0.30 | **0.78** |
  | intercept-slope correlation | 0.50 | **0.367** (absolute) |

  The bias does **not** shrink with more clusters — it persists across 60, 120
  and 240 species — on fits that are otherwise healthy (converged,
  positive-definite Hessian, valid `sdreport`). The cause is too little
  information per cluster: with a handful of single-trial binary observations
  per species, the sampling variance of each species' estimated slope is
  comparable to the true between-species variance itself, so roughly half the
  spread across species is sampling noise. The identical design recovers cleanly
  under a Gaussian response, which is what rules out an engine problem.

  **Do not read a random-slope variance or correlation from sparse binary data
  as calibrated.** The remedy is more information *per* grouping level — more
  replicates per species, or multi-trial `cbind(successes, failures)` data
  instead of single 0/1 draws — rather than more species. Note also that the
  binomial slope routes are covered by a **structural** contract only: those
  tests check that the model fits and reports the right shapes, and
  **deliberately do not certify variance recovery or interval calibration**. The
  corresponding recovery test is deliberately skipped rather than passed by
  retuning its data-generating truth.
* The reader-facing covariance grammar crosses five correlation sources
  (`none`, `animal`, `phylo`, `spatial`, and `kernel`) with three taught modes:
  independent, dependent, and latent. The one-shared-variance ("scalar") case is
  the parsimony modifier `common = TRUE` on any `indep` term.
* The retained pkgdown guides now focus on runnable, numerically inspected
  workflows: morphometrics, Gaussian latent-rank selection, binary joint species
  distribution modelling, behavioural covariance, reaction norms, phylogenetic
  covariance, missing responses, response screening, fit diagnostics, profile
  routes, and formula/reference concepts.
* `predictive_check()`, diagnostic residuals, `diagnostic_table()`,
  `check_gllvmTMB()`, and `gllvmTMB_diagnose()` provide complementary fitted-model
  checks. They diagnose a fitted response distribution and numerical health; they
  do not prove latent rank or interval calibration.
* `extract_Sigma_table()`, `plot_Sigma_table()`, and `plot_correlations()` provide
  report-oriented covariance and correlation displays. Correlation extraction is
  point-only by default; interval routes are explicit and carry an uncalibrated
  status rather than a coverage certificate.

## Changed

* **`bootstrap_Sigma()` default `n_boot` is now 999, raised from 200.**
  That is the only exported function whose bootstrap argument default changed.
  Exported extractor and `confint()` routes that call it with
  `method = "bootstrap"` still default to **`nsim = 500`** unless you pass
  `nsim` or call `bootstrap_Sigma()` yourself with a different `n_boot`.
  **Direct `bootstrap_Sigma()` calls that relied on the old default return
  slightly different interval bounds and take roughly five times longer.** Pass
  `n_boot = 200` to `bootstrap_Sigma()` to restore the previous behaviour; for
  exploratory work that remains a reasonable time-for-precision trade.

  Two distinct things bound this argument, and only the lower one is a
  correctness constraint. A percentile interval built from `B` draws is bounded
  by its widest possible realisation, whose coverage cannot exceed
  `(B - 1) / (B + 1)` whatever the data are — so below roughly `2 / (1 - conf)`
  the interval *cannot* reach the requested level. Above that threshold what
  remains is Monte Carlo error in the endpoints, which is a precision question.
  The old default of 200 already cleared the ceiling comfortably (0.990 at
  `conf = 0.95`), so this change buys endpoint precision for intervals that get
  reported — it does not fix a correctness bug. 999 rather than 1000 so that
  `(1 - conf) / 2 * (B + 1)` is a whole number at `conf = 0.95`, letting the
  bounds land on order statistics instead of being interpolated between them.

  `bootstrap_Sigma()` **warns** when `n_boot` is below the arithmetic floor or
  below the default, and returns `$coverage_ceiling` so a simulation campaign
  can assert `coverage_ceiling >= conf` on its own configuration before trusting
  its own numbers. The guard and its tests are covered; bootstrap interval
  calibration for non-Gaussian and mixed-family fits remains uncertified.

* Ordinary `latent()` now represents
  `Sigma = Lambda Lambda^T + Psi` by default. Use
  `latent(..., unique = FALSE)` for the earlier loadings-only subset.
  Source-specific and kernel latent terms remain loadings-only by default; pass
  `unique = TRUE` when their intended covariance includes the diagonal companion.
* The one-shared-variance ("scalar") covariance is now the parsimony modifier
  `common = TRUE` on any `indep` term: `indep(..., common = TRUE)`,
  `phylo_indep(..., common = TRUE)`, `animal_indep(..., common = TRUE)`,
  `spatial_indep(..., common = TRUE)`, and `kernel_indep(..., common = TRUE)` fit
  one variance shared across all traits (intercept-only). The covariance grid is
  taught as three modes -- independent, dependent, latent -- with `common =` as
  the scalar sub-case, rather than a separate fourth mode.
* Current `phylo_indep()`, `animal_indep()`, and `spatial_indep()`
  intercept-and-slope terms fit **one independent 2 x 2 (intercept, slope)
  block per trait**: within-trait correlation is estimated for `|`, fixed to
  zero for `||`, and cross-trait covariance is zero. Current `*_dep()` routes
  instead use a full 2T x 2T augmented covariance. The soft-deprecated
  `phylo_unique()`, `animal_unique()`, and `spatial_unique()` slope forms retain
  their legacy shared 2 x 2 channels; they are not aliases for the current
  `*_indep()` shape. **Admission is decided separately for each response family
  and each random-effect route**, so a combination that fits is not thereby
  validated: some routes are admitted with recovery evidence, others are
  permitted at fit time only. **This release does not publish a per-route
  coverage table, so the documentation will not tell you which of the two a
  given combination is.** Treat a successful fit as evidence that the model is
  *admissible*, not that its variance components or intervals have been
  validated. Where a route is known to be weak this changelog says so
  explicitly — see the random-slope limitation above.
* `fit$fit_health` separates optimiser success, raw and objective-scaled
  gradients, Hessian health, and `sdreport()` availability. Its `converged` field
  is conservative: optimiser success, a finite objective, and a small raw maximum
  gradient are all required. Hessian health remains a separate inference check.
* `extract_correlations()` now returns point estimates by default. Fisher-z/Wald
  bounds are heuristic sensitivity summaries; bootstrap routes are
  target-specific and are not labelled as universally calibrated. The nonlinear
  penalty-profile prototype is no longer a public route.
* Reader-facing pages no longer expose internal validation identifiers,
  development phases, agent roles, or capability bookkeeping.

## Fixed

* Standardized loading inference now uses the model-implied total variance,
  `rho[t,k] = Lambda[t,k] / sqrt(Sigma_total[t,t])`, rather than an entrywise
  loading-plus-scalar approximation. `loading_ci(method = "wald_asym")`,
  `suggest_lambda_constraint(convention = "wald_retention")`, and
  `suggest_lambda_constraint(convention = "varimax_threshold")` now account for
  every latent axis in the trait denominator; the Wald routes propagate the
  full joint fixed-parameter covariance, including fitted variance components
  and parameter-dependent link residuals. Loading CI, flagging, plotting,
  bootstrap, and `confint(..., parm = "Lambda")` outputs now label their
  `loading_scale`; raw symmetric Wald inference remains the default.

  Deterministic algebra and routing are covered, but standardized interval
  coverage is not yet calibrated. Wald retention treats the fitted varimax
  rotation as fixed, and standardized profile/bootstrap intervals are not
  currently available. Per-axis loading intervals therefore remain
  rotation-conditional sensitivity summaries rather than the primary
  rotation-invariant evidence.

* **Ordination no longer collapses when the response is on a large scale.**
  Starting values for the latent structure were built as though the response had
  a standard deviation of about 1 — a hardcoded loading start, a matching
  variance start, and latent scores beginning at exactly zero. Standardising the
  latent scores is precisely what pushes the response scale into the loadings, so
  where that assumption did not hold the fit could collapse: loadings, the
  covariance, the fixed effects, **and the correlations and communality that most
  users actually report** all came back wrong, with every convergence signal
  green. Nothing warned you.

  All three starts now follow the data. The loadings and the variance term are
  placed on the scale of the working residuals, and the latent scores are seeded
  from the data instead of from zero — scaled to unit variance, since the scores
  are standardised by definition and it is the starting *direction* that was
  missing, not the magnitude.

  For an ordinary single-tier `latent()` model on 4 traits, multiplying the
  response by 100 now reproduces every expected transformation to within about
  one part in 100,000. At a factor of 5000 it holds to about 1% in the worst of
  eight simulated datasets — looser, but well inside the 2% we accept, and the
  quantities most people report (the correlations and the communality) hold
  there too. Two other implementations of the same model do not hold that law on
  the same data: their worst cases are roughly 100% and 200% out, meaning a
  loading that should have doubled did not move. If you have worked around this
  by rescaling your response by hand, you no longer need to.

  This covers **Gaussian responses**, and the ordinary latent structure on your
  unit grouping — `latent()` and the variance term it carries. Everything else
  deliberately keeps its previous starting values: any model with a
  non-Gaussian response, the phylogenetic, spatial, kernel and random-slope
  latent terms, and the **second grouping of a nested two-tier fit** (the
  within-unit level, e.g. species-within-site). Starting values for the latent
  scores are also left alone when you give `latent()` a predictor with
  `lv = ~ ...`, because there the scores have a fitted mean rather than a free
  one.

  The reason for drawing the line there rather than wider: "multiply the
  response by 100" is only a meaningful thing to do to an unbounded continuous
  response, and that is the only case the collapse was measured on. A count or a
  presence/absence on an awkward scale may well have the same problem — but
  moving a starting value that has not been measured trades a known problem for
  an unmeasured one, which is the whole reason the old default was dangerous. If
  you fit any of the excluded forms on a response far from unit scale, rescaling
  it by hand is still worth doing.

  One case is **not** fully resolved. In a nested two-tier fit the residual scale
  error is around 2%, and that remainder is a property of the likelihood surface
  rather than of the starting values — a fit can report convergence while sitting
  some distance from the optimum, because a wide region of parameter space is
  nearly flat there. That is tracked separately and no starting value will
  address it.

* **`check_gllvmTMB()` no longer passes a binomial fit whose loading has run
  away.** The loading row could only fire when the trait's marginal prevalence
  was also extreme (at or beyond 0.9). But quasi-complete separation is a
  property of the fitted linear predictor, not of the marginal rate, so it runs
  a loading away while prevalence stays entirely ordinary — and the row was
  keyed on a quantity the pathology does not move. Across 3,944 simulated
  binomial fits the worst-affected trait's prevalence never left 0.20 to 0.807,
  and its distance from 0.5 was essentially uncorrelated with the size of the
  blow-up, while loadings reached 24,000 times the typical trait's. On one
  Bernoulli fit the row reported `PASS` with a loading 6,980 times typical and
  every fitted probability saturated, while the implied covariance was wrong by
  a factor of 156,645. A loading at or beyond `loading_runaway_thresh` (new
  argument, default 25) now reports on its own, naming the improper solution
  (Heywood case) and pointing at the loading penalty in
  `gllvmTMBcontrol(aghq_ridge = )`. The existing `loading_relative_thresh` of 8
  keeps its prevalence conjunct, because healthy fits with a sparse loading
  structure reach that level routinely — so nothing that was flagged before
  stops being flagged, including a genuinely near-constant trait, which the row
  still reports as it always did.

  A second, complementary criterion is added alongside it. A relative
  criterion cannot see a loading matrix that is inflated *as a whole*, because
  scaling every loading leaves every ratio unchanged — so
  `loading_absolute_thresh` (new argument, default 6) reports a loading that is
  simply too large on the link scale. That threshold is meaningful because the
  latent scores are standard normal by identification, making a binomial
  loading the trait's latent standard deviation in link units; a value of 6
  already implies a fitted probability indistinguishable from 0 or 1 across an
  ordinary swing of the axis. Measured over the same 3,944 fits: no healthy fit
  exceeded 3.99, none was flagged, and it reported 97.3% of degenerate fits —
  catching 14 that the relative criterion missed. Being a link-scale quantity
  it does not transport to families whose response scale is arbitrary, which is
  why this row remains binomial-only.

  Two limits on the calibration are stated plainly. It was measured on
  single-family binomial fits at the true latent rank, where it reports 96.3% of
  fits whose implied covariance is wrong by a factor of five or more, with no
  healthy fit reaching the threshold (the largest was 12.1). When the fitted
  rank is larger than the truth, several traits can inflate together, which
  lifts the very yardstick the ratio is measured against; in one such run the
  row missed 3 of 8 degenerate fits, and they were the three worst. A scale
  diagnostic, not a ratio, is the right instrument for that case and none is
  wired yet.

* **`check_gllvmTMB()` now reports a unique variance that has collapsed only
  relative to its siblings.** A Heywood case in a Gaussian or Poisson fit
  usually appears as a per-trait unique variance driven to the boundary, not as
  a runaway loading — and because `psi` is estimated on the log scale, the
  boundary is an interior point of the transformed space, so `pdHess` stays
  positive definite and nothing else objects. Across 360 fits with a
  deliberately over-specified latent rank, **58% drove a unique standard
  deviation below a tenth of its true value while reporting `convergence = 0`
  and `pdHess = TRUE`** — one reached 6e-50. The covariance itself was still
  recovered to within 7%, so this is a failure of the
  `Lambda Lambda' + Psi` decomposition rather than of the fitted covariance,
  and no recovery-based check can see it.

  `psi_rel_thresh` is raised from 0.001 to **0.01**, which reports 96.2% of
  those fits rather than 73.7%. The measured false-positive rate is **zero**
  both on 151 healthy fits and on 359 healthy fits whose true unique variances
  differ by up to a factor of 1000 — the case that decides whether the number
  transports, since a small ratio is then correct rather than pathological.
  Looser values do not transport: 0.1 reaches full sensitivity but flags 19% of
  those healthy fits. **Some fits that previously passed will now warn**; on
  this evidence they are fits with a genuinely boundary-pinned component.

* **The typical loading size is now taken over the traits being screened.**
  Previously it pooled every trait in the fit regardless of family, so in a
  mixed-family model a trait on a large response scale could set the yardstick
  for a binomial one — masking a genuine runaway, or manufacturing a spurious
  one when the other family's loadings were small.

* **Profile confidence intervals no longer lose their bounds at higher
  confidence levels.** The profile search used a fixed deviance budget that did
  not depend on `level`, and that budget was smaller than the threshold a
  profile must cross for any level above roughly 0.955. Above it the search
  could stop short and the bound was reported as infinite. On a four-trait
  Gaussian fit, `level = 0.99` returned an infinite bound for four of ten
  targets where `level = 0.95` returned all ten finite. The budget is now sized
  from the requested `level`, with headroom — merely reaching the threshold is
  not enough, because the bound is located by interpolating across it. The
  default `level = 0.95` also gains margin it did not previously have.
* **An unbounded interval is no longer reported where the bound is simply
  unknown.** A profile that stops without crossing its threshold can mean two
  different things, and only one was reported. If the profile has flattened out,
  no finite bound exists and an infinite bound is the honest answer. If the
  profile was still climbing when the search stopped, the bound is *unknown* —
  calling it infinite asserts an unbounded parameter on the strength of having
  stopped looking. The two are now distinguished from the shape of the profile
  itself, and the second returns `NA`.
* **Interval bounds are more accurate.** Bounds are now interpolated on the
  signed-square-root (`zeta`) scale rather than the deviance scale. For a
  quadratic log-likelihood `zeta` is exactly linear in the parameter, so the
  interpolation is exact there; on the deviance scale it carried curvature error
  that grew with the spacing of the profile grid. Reported bounds may shift
  slightly, and are closer to what a finer grid would give.
* **The internal coverage-study helper no longer counts an interval it could not
  compute as a success.** A missing bound was already treated as non-coverage,
  but an *infinite* bound fell through that guard, was scored as covering, and
  stayed in the denominator. A method returning an unbounded interval on every
  replicate would have reported perfect coverage. Missing and infinite bounds
  are now both excluded and reported as excluded. The helper is internal and
  unexported; the correction is recorded because any coverage figure produced
  with an earlier version of it is affected.
* Near-zero variance components are now detected **relative to their
  siblings**, not only against an absolute threshold. A boundary-pinned
  (Heywood) component — one trait's unique variance collapsing to zero — could
  previously pass every check the package had: `check_gllvmTMB()` reported
  `near_zero_psi_unit … PASS` and `fit_health$boundary_flags` stayed empty for a
  component whose variance was six orders of magnitude below the others. The
  absolute threshold is expressed on the standard-deviation scale, so the old
  `1e-4` demanded a variance below `1e-8` before flagging anything. `pdHess`
  could not catch it either: `psi` is estimated on the log scale, so a collapsed
  component is an interior point of the transformed parameter space and the
  Hessian stays positive definite there. `check_gllvmTMB()` gains
  `psi_rel_thresh` (default `0.001`) and reports the offending ratio in the
  check message; `.gllvmTMB_boundary_flags()` applies the same relative test to
  every variance block it already covered. Fits that were flagged before are
  still flagged.
* A diagonal covariance term is no longer duplicated when the `unit` and
  `cluster` columns are the same grouping factor. This removes a flat variance
  split and restores coherent covariance extraction and Wald infrastructure.
* `extract_phylo_signal()` now uses the declared species-level denominator in
  crossed site-by-species designs instead of silently returning one for every
  trait when non-phylogenetic species variance was stored at the cluster tier.
* `phylo_dep()` is treated as a full covariance parameterisation, not as a set of
  exchangeable latent axes, in rotation and weak-axis diagnostics.
* Missing or undefined link-scale residual variances now propagate as `NA`
  instead of being replaced by zero or another finite fallback. In particular,
  Student-t variance is undefined when its degrees of freedom are at most two.
* Several optional Julia-bridge shape, dispatch, missing-cell, and confidence-
  interval error paths now fail explicitly instead of silently returning malformed
  output. The bridge remains experimental.

## Deprecated compatibility syntax

* The `sigma_d2` argument to `loading_ci()`,
  `suggest_lambda_constraint()`, and `suggest_lambda_constraints()` is
  deprecated and ignored. Standardized loading denominators are now derived
  from each fitted model's total trait variance.

* `gllvmTMBcontrol(start_method = list(method = "res"))` is **soft-deprecated**
  and warns once per session. It still fits; prefer the default starts.

  It was retired on measurement. Across 89 simulated fits — Gaussian, Poisson
  and negative-binomial, `d = 1` to `3`, three and five traits — the residual
  start was **never materially better** than the default start (its three best
  margins were 0.07, 0.29 and 0.66 log-likelihood units, the scale of landing on
  a slightly different point of the same optimum), was **materially worse eight
  times**, once by 14.6 units, and was **exactly neutral at `d >= 2`**
  (objectives agreed to seven decimals in 34 of 34 fits). Every failure reported
  `convergence == 0` and a positive-definite Hessian on both sides, so the worse
  fit was silent, and restarts were not a guard: in one such fit all five
  `n_init = 5` restarts returned the same worse optimum.

  The damage concentrates at `d = 1` with three traits, the exactly identified
  corner where a per-trait variance can collapse to zero. Seeding from the
  residual covariance commits the optimiser to that matrix's leading direction,
  which there is not the best-likelihood factor. This is not a residual-noise
  problem — a start built from noise-free random-effect estimates lands in the
  same wrong place — so it is not fixable by a better residual.

* The formula parser continues to accept `unique()` as compatibility syntax;
  source-specific `*_unique()` functions remain exported soft-deprecated
  aliases. Use `indep()` / `*_indep()` in new standalone diagonal formulas.
* The scalar family -- `scalar()`, `phylo_scalar()`, `animal_scalar()`,
  `spatial_scalar()`, `kernel_scalar()` -- is soft-deprecated compatibility
  syntax that emits a one-time warning and keeps working. Use
  `indep(..., common = TRUE)` / `*_indep(..., common = TRUE)`, which fits the
  same model.
* `gllvmTMB_wide()` remains available for migration, but new wide examples use
  `gllvmTMB(traits(...) ~ ...)`.
* `meta_known_V()` remains a deprecated alias of `meta_V()`.

## Known limitations

* **Variance components: what is and is not claimed.** Point estimates are the
  package's primary inferential output, but their evidence is route- and
  regime-specific.
  Broad package-wide interval coverage is not certified. Three exact native
  pinned unrotated ordinary-Gaussian standardized-loading Wald cells have target-specific
  certificates: `(n_units=150,d=2)`, `(n_units=400,d=1)`, and
  `(n_units=400,d=2)`, restricted to structurally free strict-lower targets.
  This is one frozen DGP: trait intercepts `(-0.20, 0.10, 0.25)`, unique
  standard deviations `(0.70, 0.80, 0.90)`, and loading vector
  `(0.80, 0.45, -0.35)` for `d=1`, with second column `(0, 0.70, 0.40)` for
  `d=2`. Coverage is conditional on eligible fits (optimizer convergence,
  converged fit health, available `sdreport()`, and a positive-definite
  Hessian); availability was 98.82%, 93.38%, and 96.18% in the three certified
  cells. The `n_units=150,d=1` cell failed. No other truth-parameter regime
  inherits the result. Pinned diagnostics, Fisher-z Wald,
  arbitrary constraints, rotated or neighbouring regimes, and the global
  loading route remain uncalibrated. `profile_ci_total_variance()` now labels
  every computed penalty-profile approximation `route-only`; its former
  `certified-0.94` labels are withdrawn because retained endpoints do not prove
  exact constrained-refit convergence or target attainment. Intervals are
  route output, not a coverage guarantee.
* Interval support is target-specific. A route that returns bounds is not, by
  itself, evidence of nominal repeated-sampling coverage.
* The previous public `check_identifiability()` and `coverage_study()` prototypes
  have been withdrawn from the exported surface. Their fitted-model simulation
  designs did not establish unknown generating rank or retain every attempted
  replicate in the coverage denominator. They remain internal until redesigned
  around predeclared known-data-generating targets and complete failure accounting.
* Nonlinear penalty-profile prototypes for communality, correlation, variance
  proportions, and predictor-informed latent effects have been withdrawn from
  the exported surface. The approximation could accept loose constraints or
  unusable constrained optimisations without a complete status ledger. Direct
  TMB parameter profiles and simple linear-contrast profiles remain available;
  nonlinear routes will return only after an exact constraint and failure-
  diagnostic contract is verified.
* For single-trial Bernoulli cells, a default per-trait diagonal random effect can
  be unidentifiable and is mapped off. The fixed link-scale residual defines the
  liability convention; multi-trial or genuinely repeated designs have different
  information.
* `meta_V()` remains an important development target, but a dedicated public
  article will wait until its supported estimands, diagnostics, and validation
  evidence form a complete reader path.
* More advanced or weakly evidenced draft articles have been retired rather than
  published as capability claims. Their topics can return when the underlying
  model, extractor, diagnostics, comparison, and uncertainty path are ready.

# gllvmTMB 0.2.0

Earlier development release establishing the stacked-trait R/TMB engine, the
long-format API, initial covariance keywords, simulation helpers, and extractor
infrastructure.

## Changed

* **Ordinary `latent()` now includes a per-trait `Psi` by default**
  (`Sigma = Lambda Lambda^T + Psi`). Earlier builds fit loadings-only
  (`Lambda Lambda^T`). Pass `latent(..., unique = FALSE)` for the old
  rotation-invariant loadings-only subset.
* **The `residual` argument on `latent()` was renamed to `unique`.**
  `residual` remains a soft-deprecated alias.
* **`unique()` and source-specific `*_unique()` are soft-deprecated**
  compatibility syntax. For standalone marginal diagonal tiers use `indep()` /
  `*_indep()`; ordinary `latent()` now carries `Psi` by default.
* **The scalar keyword family** (`scalar()`, `phylo_scalar()`, and related
  `*_scalar()` helpers) is soft-deprecated. Use `indep(..., common = TRUE)` /
  `*_indep(..., common = TRUE)`, which fits the same one-shared-variance model.
* **`gllvmTMB_wide()` is soft-deprecated.** New wide-data examples use
  `gllvmTMB()` with the `traits(...)` LHS marker.
* **`meta_known_V()` is a deprecated alias of `meta_V()`.**

See the later release sections above for subsequent syntax and scope changes.

- `flag_unreliable_loadings()` now uses the scalar unit loading tier by default, matching its documented behavior. Explicit loading-tier choices and the existing Wald/profile inference boundaries are unchanged. Julia bridge methods help now documents `x` only once.
