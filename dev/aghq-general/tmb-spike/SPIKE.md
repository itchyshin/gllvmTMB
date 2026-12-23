# Spike: nested adaptive GH inside a TMB tape (rank-two Poisson)

Files: `nested_pois2.cpp`, `common.R`, `run-spike.R`, `mem.R`, `run-spike.log`, `mem.log`.
All numbers below are copied from `run-spike.log` (run-spike.R, one seed) and `mem.log` (mem.R, peak memory measured in fresh processes with `/usr/bin/time -l`). One dataset (seed 1, n = 40, p = 5), one parameter point, one machine. Nothing here is a coverage or accuracy claim about the estimator, only about the computation.

## Question
Can a TMB template compute the nested adaptive Gauss-Hermite likelihood with the modes found inside the tape, so that TMB's gradient is the exact gradient of the reported objective?

## What was built
`nested_pois2.cpp` runs, per site, `m_out` plain-AD Newton steps for the 2-dimensional mode (starting from a warm start `z0` passed as data), each step calling the per-cell adaptive inner rule (`m_in` Newton steps from u = 0, then `ki` nodes) for the moments d1 and w. It then applies the `ko x ko` outer rule at mode + R^{-1} node with the log-determinant term, exactly as in `nested()`. `random = NULL`; nodes and log-weights are data. Log-sum-exp uses TMB's `logspace_add`. It compiled on the first try.

## (a) Value agreement at a point near truth (loglik scale)
| rule | R nested() | TMB (m_out = 12, m_in = 12, converged z0) | TMB minus R | minus direct() |
|---|---|---|---|---|
| ko = ki = 9 | -486.001006198917 | -486.001006198917 | 5.7e-14 | -7.1e-05 |
| ko = ki = 15 | -486.000935412593 | -486.000935412593 | 0 | -6.8e-08 |

`direct()` (Gauss-Legendre) gives -486.000935344635.

## (b) Gradient check (ko = ki = 9, m_out = 12, m_in = 12, 19 parameters)
Reference: Richardson central difference (h = 1e-5) of R `nested()`, which re-solves all modes at each point. Gradient scale: max abs 8.17, mean abs 3.43.

| comparison | max abs difference |
|---|---|
| TMB gr() vs central difference | 9.9e-09 |
| cheap Fisher gradient `nested(grad = TRUE)` vs central difference | 3.4e-04 |

So TMB's gradient agrees with the finite-difference gradient of the reported objective to about 1e-9, about 4 orders of magnitude tighter than the Fisher-identity gradient. The remaining 1e-8 is plausibly finite-difference noise; I did not separate that out.

## (c) Dependence on warm start and step counts (ko = ki = 9)
`dF_warm` is the absolute change in the objective between z0 = 0 and z0 = converged modes. Full grid in the log.

| m_out | dF_warm (all m_in in 4, 8, 12) | dG_warm (max abs, gradient) |
|---|---|---|
| 2 | 1.4e-07 | 6.5e-07 |
| 4 | 5.7e-14 or less | 2.0e-13 or less |
| 8, 12, 16 | 1.1e-13 or less | 2.5e-14 or less |

The objective stops depending on z0 to 1e-10 at m_out = 4 (already true there for every m_in tried; m_out = 2 is not enough). This is on this dataset, where z = 0 is a reasonable start.

Inner steps: against R `nested()` (which converges the inner mode fully), m_in = 4 leaves a bias of 3.6e-09 in the objective and 2.7e-07 in the TMB-vs-central-difference gradient. m_in = 8 and 12 give 5.7e-14 and 9.8e-09 (same as the m = 12 row in (b)). So m_in = 8 is enough here; m_in = 4 is close but not converged.

## (d) Cost, n = 40, p = 5, one fn(), one gr(), one retape
| ko = ki | m_out | m_in | tape ops | tape memory | fn | gr | MakeADFun (taping) | retape |
|---|---|---|---|---|---|---|---|---|
| 9 | 4 | 4 | 2.36 M | 37.0 MB | 0.022 s | 0.068 s | 0.32 s | 0.29 s |
| 9 | 4 | 8 | 3.06 M | 44.6 MB | 0.025 s | 0.076 s | 0.32 s | 0.34 s |
| 9 | 6 | 8 | 3.14 M | 45.9 MB | 0.025 s | 0.078 s | 0.34 s | 0.32 s |
| 9 | 8 | 8 | 3.23 M | 47.2 MB | 0.026 s | 0.094 s | 0.38 s | 0.33 s |
| 15 | 4 | 8 | 10.8 M | 168.3 MB | 0.100 s | 0.316 s | 1.53 s | 1.22 s |

Peak resident memory of a fresh process (taping plus one fn and one gr), from `mem.log`: about 0.26 GB for a tiny model (n = 10, ko = 3, which approximates the R plus TMB baseline), 0.80 GB for n = 40 ko = ki = 9 (m_out 6, m_in 8), 2.17 GB for n = 40 ko = ki = 15. The tape is a small share of that peak; the rest is taping and sweep working memory. Increasing m_out is cheap (about 0.09 M ops per extra step at n = 40) because the outer Newton steps cost n x p cells, while the final tensor rule costs n x ko^2 x p cells.

For comparison, R `nested()` value-only at n = 40, ko = ki = 9 takes 0.0097 s per call (it converges every mode and is vectorised). The TMB value is about 2.6 times slower than the R value; a TMB gradient costs about 0.08 s.

## (e) n = 200, p = 5, ko = ki = 9
| m_out | m_in | tape ops | tape memory | fn | gr | MakeADFun | retape |
|---|---|---|---|---|---|---|---|
| 4 | 8 | 15.3 M | 222.9 MB | 0.125 s | 0.380 s | 1.78 s | 1.57 s |
| 6 | 8 | 15.7 M | 229.2 MB | 0.129 s | 0.390 s | 1.67 s | 1.61 s |

Peak resident memory for m_out 6, m_in 8: 2.99 GB. R `nested()` value-only: 0.064 s. Tape size and time scale about linearly in n (n x 5 gives about 5 x the ops).

## (f) Full fit, n = 40, nlminb with the TMB gradient
Start: truth plus N(0, 0.05) noise, ko = ki = 9, m_out = 6, m_in = 8, warm start from the converged modes at the start point, sd lower bound 1e-3.

| item | value |
|---|---|
| convergence code | 0 ("relative convergence (4)") |
| iterations / fn evals / gr evals | 49 / 61 / 50 |
| time | 5.6 s |
| final objective (negative loglik) | 478.798281953 |
| TMB gradient at solution, max abs | 2.75e-03 |
| R `nested()` central-difference gradient at solution, max abs | 2.75e-03 |
| R `nested()` loglik at solution | -478.798281953 (matches the TMB objective) |

The TMB gradient and the finite-difference gradient of the re-solved R objective agree at the solution, so the optimiser was following the true gradient. The optimiser stopped on relative convergence with a max gradient of 2.8e-3, not a tight stationary point. The fitted parameters are far from the truth (for example the five unique sds: fitted 0.001, 0.223, 0.178, 0.085, 0.639 against true 0.58, 0.364, 0.496, 0.338, 0.38; the first fitted sd sits at its 1e-3 lower bound, where the in-tape inner rule is least tested; see the log). With n = 40 and p = 5 the likelihood is flat in places, so I make no statement about estimator quality from this fit.

## What worked
- Compile and AD worked first time; no AD problems with `logspace_add`, `lgamma` on data, or the in-tape Newton loops.
- Objective equals the R nested rule to 6e-14 at both rule sizes.
- TMB's gradient equals the finite-difference gradient of the fully re-solved objective to 1e-8 or better, which the Fisher-identity gradient does not.
- Warm-start dependence disappears to about 1e-13 by 4 outer Newton steps.

## What did not, or is untested
- Speed: TMB value is slower than the vectorised R value at both n (2.6x at n = 40, 2x at n = 200), and memory is heavy (3 GB peak at n = 200; 2.2 GB at ko = ki = 15, n = 40). Tape size grows with ko^2 (ko 9 to 15 gives 3.5x ops).
- No step-length guard in the Newton loops, and the inner start is u = 0. The R reference uses a safeguarded start and damped outer steps. Only sd > 0 and a benign start were tested. Sparse or large counts, large loadings, or sd near 0 could make a fixed-step undamped Newton diverge; this was not tried. (Division by `det` and `sqrt(h22 - r12^2)` are also unguarded.)
- `w` is not clipped at 0 (R clips with pmax); not needed here.
- Only one dataset, one seed, one parameter point for (a) to (c). The 1e-10 threshold for m_out is not shown to hold elsewhere.
- Tape was recorded at one parameter point; if the tape were reused far away the fixed step counts would be the thing to recheck.
- Peak memory was measured by process RSS, which includes R and TMB overhead, not a clean tape-only number.

VERDICT: viable with caveats

Caveats: exact gradient of the reported objective is confirmed (about 1e-8 against central differences, value equal to R to 6e-14), but cost is 2 to 3 times the vectorised R value and 0.8 to 3 GB peak memory at n = 40 to 200 with ko = ki = 9, growing fast with ko; robustness of undamped fixed-step Newton in the tape is untested beyond one benign dataset.
