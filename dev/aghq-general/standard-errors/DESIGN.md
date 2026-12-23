# Standard errors for the nested AGHQ engine: design

22 December 2026. A proposal. No package code changed and no study has run. **Measured** means a number I computed or read
from saved results. **Assumed** means a guess.

## Recommendation
Build standard errors (SEs) for trait means, total variances and correlations. Take them from the curvature of the AGHQ
log-likelihood. Show them only when the user calls `standard_errors(fit)`, with a label saying the intervals are still being
checked. `confint()` keeps refusing and AGHQ-POIS-01 stays partial. First merge an internal function with tests. Then run the
study.

## 1. Which quantities, and how
Rotating the factors changes loadings but not the fit, so a loading has no SE of its own here. We report only quantities that
do not change under rotation. Sigma is the link-scale covariance.

| Quantity | Scale for the SE | First version? |
|---|---|---|
| Fixed effects | link scale | yes |
| Total variance of a trait (diagonal of Sigma) | log | yes |
| Correlation of two traits | Fisher z | yes, with refusals (section 2) |
| Communality (shared part of the variance) | logit | study only |
| Unique variance, single loadings | none | no |

Communality equals 1 whenever a unique SD is zero, and logit(1) is infinite. In my 74 sparse fits, 157 of 444 unique SDs
(35%) were at zero, so many communalities would have no SE. Unique variances are the quantity of the rank-one study, so they
stay out.

**Curvature.** Move each parameter up and down by a small step and difference the moment gradient. Average the matrix with
its transpose, invert it, and carry it to each quantity with the delta method. The moment gradient is the derivative of the
true integral, not of the finite rule. So the result must be checked against the reported objective.

Measured on four new Poisson panels (8 traits, 2 factors, 9 nodes; true values new each time):

| Panel | Fit, CPU s | SE, CPU s | SE / fit | Step 0.01 v 0.001 | 15 v 9 nodes |
|---|---|---|---|---|---|
| 100 sites, complete | 88 | 5.0 | 5.7% | 9e-4 | 2e-4 |
| 100 sites, 30% missing | 78 | 4.3 | 5.5% | 3e-4 | 3e-4 |
| 100 sites, one start | 24 | 5.3 | 23% | 5e-4 | 2e-4 |
| 300 sites, complete | 218 | 16.2 | 7.4% | 6e-4 | 1e-4 |

- The last two columns are the largest relative change in any SE. Step 0.0001 changed SEs by less than 1e-5.
- Along all 27 to 29 curvature directions, second differences of the objective itself agreed with the matrix to 0.1% (step
  0.03).
- **Use step 0.001.** For a unique SD below 0.01, use a tenth of that SD: by algebra the fixed step is about 50% wrong at an
  SD of 0.001.
- The full matrix from objective values alone needs about 1,700 evaluations, 1.3 fits (calculated). So the package uses the
  gradient, and only the tests use the objective.
- The loadings-only AGHQ route lets TMB differentiate a rule whose nodes are held fixed. The nested engine re-centres its
  nodes at every call, so its curvature includes that movement. They are not the same calculation.

## 2. Awkward cases
"Refuse" means: print the estimate, leave the SE empty, and give the reason in words.

| Case | What to do |
|---|---|
| Fit not converged, too few nodes (`node_change` above 0.01), or curvature matrix nearly singular | Refuse everything |
| Unique SD at zero (below 1e-4) | Hold it at zero. Give the other SEs and say it was held |
| Unique SD from 1e-4 to 0.05 | Treat it as free, with the smaller step |
| Correlation beyond 0.99 in size | Refuse that correlation |
| Some starts ended worse, failed, or only one ran | Give SEs from the best start, and keep the note |
| Two equally good starts (within 1e-4) with different Sigma, or a pattern with more than one answer | Refuse variances and correlations |
| Pair never recorded together / at fewer than 10 sites | Refuse / give the SE with the existing caution |

- **Why hold zeros.** Saved results: total variances were covered 91.3% of the time when the unique SD was at zero, and
  95.6% otherwise. This is a known weakness, so the study reports it separately.
- **Near zero.** This is rare but causes a jump. Of 444 SDs, 2 were between 1e-4 and 0.05. In one, the SE of the log
  variance was 0.80 with the SD free and 0.49 with it held. Correlations are worse: an SE of 69 on the z scale when the
  partner SD was at zero. That says nothing. The 0.99 rule removes it.
- **Correlations at 1 or -1.** With one factor and both unique SDs at zero, the model forces this. The saved intervals then
  held the truth 0.1% of the time. The 0.99 rule catches these and near misses.
- **Sparse data stay a problem.** After the 0.99 rule, coverage was 89.6% (2 trials) and 92.4% (counts near 0.3) in the
  saved results. It was 89.1% (Monte Carlo error 1.8) in my 74 new sparse fits. All 353 saved misses in those two settings
  were on one side: the true correlation was stronger than the interval allowed. The cause is not known. A better SE may not
  repair it; a profile might.
- **Two starts, one height.** The engine now stores only the objective of each start. It must also store Sigma for the
  starts within 1e-4 of the best. This is a small change.

## 3. What the user sees
| Option | For | Against |
|---|---|---|
| A. `standard_errors(fit)`, then `summary(fit)` | Known function, no new name, asked for | One extra line |
| B. Automatic when `se = TRUE` | Nothing to learn | Looks like an approved result before the study |
| C. A new function | Fully separate | One more name to find |
| D. Unlock `confint()` | Most natural | Ruled out by the maintainer |

**Recommend A now, and B only if the study passes.** The message that `summary()` prints today would name the exact line to
type, so nobody gets stuck. `summary()` then fills the `Std.Err` column for means and adds a small table: quantity, estimate,
scale, estimate on that scale, SE, note. It must show the estimate on the SE's scale, or users will add 1.96 SE to the wrong
number. One line under the table: "Approximate standard errors. How often intervals built from them hold the true value is
still being tested." No interval is printed. Store the result in its own field, not in `sd_report`, which other functions
read. `vcov()`, `tidy(conf.int = TRUE)`, `predict(se.fit = TRUE)` and the profile functions keep refusing.

## 4. Coverage study
**What the rank-one study teaches.** It profiled one unique variance, which we do not offer. At 800 sites it had 188 and 185
hits of 200. The rule needed at least 189 in each of six groups. I computed that a perfect 95% method passes one group 70% of
the time and all six only 12%. So the miss does not show that the method is wrong, and it does not show that it is right.
Status stays partial. In the saved 800-site fits, our quantities covered 94.4% to 95.8% (one true parameter set per setting).
**Data.** Every dataset gets its own intercepts, loadings and unique SDs, as in the missing-cell study.

| Setting | Model | Sites | Datasets | Role |
|---|---|---|---|---|
| A, B, C | Poisson, 8 traits, 2 factors | 100, 300, 800 | 500 each | rule |
| D | as B, 30% missing at random | 300 | 500 | rule |
| E | binomial, 4 trials, 6 traits, 1 factor, variances as in saved cell 4 | 300 | 500 | rule |
| F | as B, mean counts 0.2 to 0.5 | 300 | 300 | reported |
| G | as B, half the unique SDs 0 to 0.1 | 300 | 300 | reported |

**How many datasets.** One interval per dataset needs 1,421 datasets to tell 95% from 93% (90% power, two-sided 5%). We pool
traits within a dataset. In the saved fits, the 8 to 28 intervals of one dataset were partly alike: the variance grew 1.0 to
1.4 times for most means and variances, and about 1.8 to 3 times for correlations. Allowing for that, about 230 datasets are
enough. I propose 500, so that near-95% methods rarely get an unclear answer. Pooling can hide a bad corner, so results are
also split by true correlation, by zero SDs, and by which side was missed.
**Denominators.** Every dataset counts. Report (i) coverage of the SEs given, (ii) the share refused, by reason, and (iii)
coverage with each refusal counted as a miss. Errors and timeouts are refusals. **Rule, for means, variances and correlations
in A to E.** Standard errors are clustered by dataset. All bounds are one-sided 95%.

- PASS: the lower bound of (i) is above 93%, and SEs were given for at least 95% of means, variances and correlations.
  The verdict always shows (i) and (iii) side by side. Refusing the worst correlations raises (i): in the saved fits,
  dropping those beyond 0.99 moved it from 92.8% to 94.6%.
- FAIL: the upper bound of (i) is below 94%, or too few were given.
- Otherwise, or if both hold, UNCLEAR: the warning label stays.

The saved two-factor and 4-trial settings refused 0% to 3.6% of correlations, so 95% is reachable. Chances from 4,000
simulated studies, coverage part only (means or variances / correlations):

| True coverage | PASS | FAIL |
|---|---|---|
| 95% | >99.9% / 100% | 0% / 0% |
| 94.5% | 97% / 99% | <0.1% / <0.1% |
| 94% | 76% / 87% | 4% / 4% |
| 93% | 6% / 6% | 71% / 85% |

A true 95% method passes all 15 checks 99.5% of the time. A true 94.5% method does so 72% of the time. So each quantity and
setting gets its own verdict; one miss does not sink the rest.

**Comparators.** (1) Laplace Wald on every dataset. (2) Parametric bootstrap on 20 datasets of A, 200 refits each, to
compare SEs with the spread of refits. Twenty cannot measure coverage.

**Cost, corrected after review.** The first estimate (430 core-hours) used timings from a quiet machine. In the missing-cell
study, with 100 fits running at once on Totoro, one fit took about 250 s at 100 sites and 850 s at 300 (measured). I assume
2,500 s at 800 sites, 1,300 s for F, 1,000 s for G and 70 s for E.

| Part | Core-hours |
|---|---|
| A to E | 630 |
| F and G | 190 |
| SEs, 6.5% of fit time | 55 |
| Bootstrap, 20 datasets of A, 200 refits each from one start | 70 |
| **Total** | **about 950** |

That is about 5 hours on 200 cores and 6.5 on 150. **It is over the 3-hour line**, so it needs a timed pre-run and
Shinichi's yes. With 300 datasets instead of 500 in C it is about 800 core-hours, or 4 hours on 200 cores.
The profile check is left out: the engine cannot hold a correlation fixed, and that would be new code.

**To fix before the pre-run:** the exact ranges of the true values in E, F and G, with the share of correlations expected to
be refused; and a number for "nearly singular" (a ratio of largest to smallest eigenvalue).

## 5. Smallest first step
One internal function, `.aghq_nested_se(fit)`, that returns the table with a reason for every empty SE. No user sees it.
Tests:

1. The curvature agrees with second differences of the objective (0.5%) and with an integral that shares no code with the
   engine (1%), with and without missing cells.
2. SEs of Sigma do not change when factors are rotated, signs flipped or traits reordered.
3. With all loadings and unique SDs held at zero, SEs of means equal those from `glm()`.
4. A zero SD is held; one at 0.005 uses the small step; both agree with the objective. SDs just above and just below 1e-4
   show which rule was used.
5. Each refusal in section 2 has a fixture and a message.
6. `confint()`, `vcov()`, `tidy(conf.int = TRUE)` and the profile functions still refuse.
7. Changing the value stored in a missing cell changes nothing.

Next: storing Sigma per start, then the timed pre-run, then your approval, then the study.

## 6. Decisions for the maintainer
1. **Where SEs appear.** Recommend `standard_errors(fit)` with a label now, automatic only after a pass.
2. **What to offer.** Recommend means, total variances and correlations. No communalities yet.
3. **When to refuse a correlation.** Recommend beyond 0.99, never-seen pairs and two-answer fits. In sparse data keep the SE,
   and add a warning if F confirms the problem.
4. **The study.** Recommend the settings and three-way rule above, about 5 hours on 200 cores, after a timed pre-run.

## Not covered
Three factors, binomial with two factors, covariates, models with the wrong number of factors, and missing cells that depend
on unseen values. My timings come from four fits on a busy Mac.
