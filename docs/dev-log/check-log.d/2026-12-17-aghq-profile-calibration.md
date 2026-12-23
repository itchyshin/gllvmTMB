# Rank-one Poisson AGHQ profile calibration pilot

AGHQ-POIS-01 remains partial. The Totoro pilot used 36 fresh complete
rank-one Poisson panels with 200 sites and five traits. There were 12
panels per true focal variance. The script used 15-node unpenalised
AGHQ and `aghq_psi_profile()`. The matched Laplace profile refit the
remaining parameters through the existing TMB objective. The Laplace
zero grid point used a variance of 10⁻¹².

| True focal variance | AGHQ retained truth | Laplace retained truth | AGHQ ruled out zero | Laplace ruled out zero |
|---:|---:|---:|---:|---:|
| 0 | 12/12 | 11/11 | 0/12 | 0/11 |
| 0.0144 | 11/12 | 11/12 | 1/12 | 1/12 |
| 0.1225 | 12/12 | 12/12 | 2/12 | 2/12 |

The table applies the same candidate likelihood-ratio cutoff of 3.84
to both methods. All 36 unrestricted fits per method converged.
One Laplace constrained refit at zero failed in the zero-truth group
and is absent from the evaluable denominator of 11. The pilot evaluated
individual variance values. It did not establish confidence interval
coverage.

The local evidence bundle `poisson-profile-calibration/` retains
`pilot.R`, `run.sh`, `summarize.py`, `calibration.csv`, and raw refit
records. The campaign used `bash run.sh` and `python3 summarize.py`.
The documentation change was checked with `git diff --check` and
`Rscript --vanilla dev/gapclose/build-capability-status.R --check`.
No package tests or simulation reruns were needed for the register edit.
