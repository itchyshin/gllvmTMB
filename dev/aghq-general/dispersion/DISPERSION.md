# Can sigma_j and the dispersion be estimated from one row per cell?

Question: for the nested engine (`R/aghq-nested.R`), model eta_ij = beta_j + Lambda_j' z_i + sigma_j u_ij, one row per site and trait. Can sigma_j (unique SD) and the per-trait dispersion (NB2 phi_j, Gamma shape a_j) both be free?

## Verdicts

- **Poisson**: fine. There is no dispersion, so sigma_j is the only extra variation.
- **Gamma (log)**: admit with conditions. The two are separable, but only through the third moment, so phi is weak when phi is 20 or more.
- **NB2 (log)**: refuse the free-sigma plus free-phi fit as a default. It separates only when counts are large and overdispersion is strong.

## Where the package stands today (cited, not tested by me)

- The nested kernels cover only Poisson and binomial: `R/aghq-nested.R:19` (min_size 1) and `:27` (binomial, min_size 2, comment at `:25`). The trial rule is enforced at `:75`.
- Default `latent()` keeps a free Psi for NB2 and Gamma. The single-observation Psi gate in `R/fit-multi.R:8229-8240` lists only ordinal (ids 14, 20), single-trial binary (id 1) and multinomial (id 16). NB2 (id 5) and Gamma (id 4) are not in it.
- Their dispersions are free per trait at `R/fit-multi.R:7021` and `:7023`. So today, on one row per cell, both Psi_j and phi_j are free. Nothing gates it.
- The register marks FAM-08 NB2 and FAM-09 Gamma as `covered` (`docs/design/35-validation-debt-register.md:204-205`) on recovery tests. As written, those rows do not say that Psi and phi were separated on single-row cells. I did not read the test files: UNVERIFIED.
- FAM-07 (nbinom1) already records a "phi-versus-latent-variance confound" (`:203`). The same problem is known for NB1.
- The ordinal gate comment at `R/fit-multi.R:8222-8227` is the precedent: a flat ridge that Laplace climbs.

## Theory (derived by hand; the numbers below check it)

Let T^2 = lambda_j^2 + sigma_j^2 be the total normal variance of trait j. The mixing factor is lognormal(beta, T) times Gamma(phi, 1/phi).

1. **Mean.** E[y] = exp(beta + T^2/2) for both families. It fixes only beta + T^2/2. So beta and sigma are tied in the mean alone.
2. **Variance.** With r2 = E[y(y-1)]/E[y]^2 (NB2) or E[y^2]/E[y]^2 (Gamma): r2 = exp(T^2) (1 + 1/phi). The first two moments see only this product. Along the curve exp(sigma^2) (1 + 1/phi) = constant, sigma and phi trade off exactly. **The first two moments cannot separate them.**
3. **Third moment.** r3 = exp(3 T^2) (1+1/phi)(1+2/phi), so r3 / r2^3 = 1 - 1/(phi+1)^2. This depends on phi alone. That is the only route to separation. The gap from 1 is about 0.028 at phi 5 and 0.0023 at phi 20. It shrinks like 1/phi^2.
4. **Gamma on the log scale.** log y has cumulants k2 = T^2 + trigamma(phi), k3 = psigamma(phi, 2), about -1/phi^2. The normal part adds only to k1 and k2.
5. **NB2 is harder than Gamma.** The same shape signal sits behind Poisson noise, and the count must be large to see third-order structure.
6. **Cross-trait covariances** give lambda_j lambda_k, so lambda_j is known from p >= 3 traits at rank one. They add nothing about T_j beyond the trait's own marginal. This argument I only checked by the profile runs below, not by a full joint information matrix: UNVERIFIED.
7. **Mixing sigma and phi across traits.** If phi is shared by all p traits, its information adds, so SE(log phi) falls by about 1/sqrt(p). Arithmetic from the table, not simulated: UNVERIFIED.

## Numbers 1: single-trait marginal, exact expected information

`fisher.R` -> `fisher-main.csv`. Parameters (beta, T, log dispersion), 36 settings. Computed twice, with 80 and 160 Gauss-Hermite nodes (and 4000 and 8000 y-grid points for Gamma); largest relative change 4.5e-7, probability mass 1.0000. An independent Monte Carlo score check (30,000 draws, `controls.R`) matches the exact SEs to 2.5% and the correlation to 0.001. Gamma information does not depend on the mean, as it should.

SE at n = 300 (sites), mean 5. Full grid, n = 100 and 1000 are in the CSV.

| family | T | disp | corr(T, log disp) | SE(T) | SE(log disp) |
|---|---|---|---|---|---|
| Gamma | 0.3 | 5 | 0.915 | 0.054 | 0.27 |
| Gamma | 0.7 | 5 | 0.957 | 0.078 | 0.82 |
| Gamma | 0.7 | 20 | 0.997 | 0.215 | 10.4 |
| NB2 | 0.3 | 5 | 0.961 | 0.130 | 0.76 |
| NB2 | 0.7 | 5 | 0.981 | 0.168 | 2.11 |
| NB2 | 0.7 | 1 | 0.858 | 0.115 | 0.30 |
| NB2 | 0.7 | 20 | 0.998 | 0.464 | 23.6 |

Reading: the correlation is above 0.85 everywhere and above 0.95 for phi >= 5. With phi unknown, SE(T) is 1.5 to 28 times what it would be with phi known (column `infl_T`). At phi = 20, SE(log phi) of 1.4 (Gamma, T 0.3) to 60 (NB2, mean 1, T 0.7) means phi is not estimated. At n = 1000 SE(log phi) falls only by 1.8, so n cannot rescue phi >= 20.

## Numbers 2: rank one, p = 4 to 6, profile of the likelihood over phi_1

`profile.R`, all 4p parameters free, n = 300, true sigma = 0.5, true phi = 5, mean 5. Deviance is 2 x (profile minus best). The nodes (11 to 13 z, 20 to 24 u) are coarse, so each profile point is re-evaluated on 30 x 60 nodes (NB2 runs) before the deviance is taken; the Gamma run was not re-evaluated per point (free-fit check only, difference 0.05).

- **NB2, p = 4** (`profile-nb2-s1-n300-p4-R1.csv`): phi 2.5 / 5 / 10 / 25 / infinity gives deviance 0 / 0.53 / 0.82 / 0.91 / 1.01, with sigma_1 = 0.33 / 0.55 / 0.64 / 0.69 / 0.72. **Switching the dispersion off entirely (Poisson-lognormal) is not rejected** (3.84 is the 5% line). sigma_1 absorbs it.
- **Gamma, p = 5** (`logs/run-gamma-s1-partial.log`, stopped after 6 of 7 points, machine overloaded; phi 20 hit the iteration cap): phi 1.25 / 2.5 / 5 / 10 gives nll above best by 33 / 6 / 0.9 / 0.1 (deviance 66 / 12 / 1.8 / 0.2). The lower side is sharp, the upper side is open. An earlier identical-data run (old tolerances, log overwritten, numbers copied from the console) gave deviance 45.8 at phi 276: infinity is rejected, but anything above about 10 is not.
- **NB2, p = 6, seed 2** (`partial-nb2-s2-n300-p6-R1.csv`, `logs/run-nb2-s2-p6.log`): UNRELIABLE. The phi = 5 fit stopped at the iteration cap and sigma_1 hit its floor at phi 2.5 and 10 (deviance 32 at phi 10 is an optimiser stall, not evidence). I report no conclusion from it.

## Controls

`controls.csv` (information) and `profile-*` (profile).

- **Positive (separation easy): Gamma with R replicate rows per cell sharing u.** corr(T, log disp) = 0.94 / 0.15 / 0.02 for R = 1 / 3 / 10, SE(log disp) at n = 300 of 0.47 / 0.055 / 0.026. In the profile (n = 150, p = 4, R = 4): deviance 100 at phi 2.5, 141 at phi 10, 1118 at phi 25.
- **Negative (impossible): Gaussian identity, one row per cell.** Only T^2 + tau^2 reaches the likelihood. Information correlation -1.0000, condition number 1.6e15. In the profile, tau 0.25 and 0.5 give deviance 0.12 and 0 with sigma_1 moving 0.73 to 0.61; tau >= 1 exceeds the total so sigma goes to 0 and the deviance rises (boundary, as expected). The tau 0.1 point (deviance 20) is a quadrature artefact, not a likelihood property: the cell density is narrower than the node spacing even at 60 nodes. Treat it as void. It also shows non-adaptive nodes fail for sharp cells.

## Conclusions and conditions

- **Gamma: admit with conditions.** (a) n >= 300 sites per trait; (b) after the fit, require corr(T_j, log a_j) < 0.99 and SE(log a_j) < 1, otherwise report only the combination exp(sigma_j^2)(1 + 1/a_j) and flag a_j as not separated; (c) expect a_j >= 20 to fail (b) at any n up to 1000. Sharing a_j across traits (condition 7) is the cheaper fix, UNVERIFIED.
- **NB2: refuse** free sigma_j and free phi_j on single rows as the default. The failing region is mean <= 5 or phi >= 5. It works when counts are large and overdispersion strong, for example mean >= 20 and phi <= 1 (SE(log phi) 0.13 at n = 300), which no gate can check before fitting. Admit only with phi shared across traits, or with a ridge on log phi, or with sigma_j fixed, and say which.
- **Poisson, binomial (>= 2 trials)**: unchanged.
- **Today's package** has this exposure already for NB2 and Gamma under default `latent()` (see above). That is a finding for the main agent, not a change I made.

## What would change my mind

- A real or simulated NB2 data set at mean >= 20 where the profile deviance for phi = infinity exceeds 3.84 across several seeds.
- Replicated rows per cell (R >= 3 cuts the correlation to 0.15).
- A tested shared-phi or ridge fit with coverage on 100 or more datasets.
- A fix to the non-converged runs (the p = 6 NB2 run, Gamma phi = 20).

## Not settled

- Joint (multi-trait) information matrix was not computed (point 6 of the theory).
- Only three profile datasets with usable convergence; single seeds, no coverage.
- Gamma and NB2 means above 5 and T = 0.3 were checked only through the single-trait table.
