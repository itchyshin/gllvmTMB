# Nine-node Bernoulli AGHQ replication on v0.9.3

AGHQ-BIN-02 remains partial. Totoro ran the tagged source at
`cc61458836164344946f9e0bd59598626e0c0bea` with R 4.6.1.
The four complete, moderate-prevalence rank-two Bernoulli logit
scenarios crossed 100 and 250 sites with true slopes of 0 and 0.6.
Each scenario used 250 fresh eight-trait datasets, nine nodes per
dimension, unpenalised loadings, and a 120-second fit-and-audit limit.

| Sites | True slope | Timeouts | Reported missing | Reported covered / available | Fully adapted missing | Fully adapted covered / available |
|---:|---:|---:|---:|---:|---:|---:|
| 100 | 0 | 0 | 74 | 173/176 | 1 | 243/249 |
| 250 | 0 | 0 | 27 | 217/223 | 0 | 243/250 |
| 100 | 0.6 | 0 | 89 | 160/161 | 0 | 247/250 |
| 250 | 0.6 | 0 | 32 | 210/218 | 0 | 241/250 |

At 100 sites and true slope 0.6, the mean slope error was +0.394 and
the median was +0.144. At 250 sites and true slope 0.6, the fully adapted
interval covered in 96.4% of attempts. The package interval was
available and covered in 84.0% of attempts.

The local replication bundle retains the protocol, worker, seeds,
fit-level results, and session information under
`aghq-pilot/replication-0.9.3/`. Its source archive SHA-256 is
`671132ef095c33a4ff671c09a139003e0c654087dbf8017359a083a56f6eb816`.
The campaign ran `bash run.sh pre-run.tsv 4`, then
`bash run.sh jobs.tsv 24` and `Rscript --vanilla summary.R`.
The final manifest contained 1,000 unique jobs and seeds.
The register update was checked with `git diff --check` and
`rg '^\| AGHQ-BIN-02' docs/design/35-validation-debt-register.md`.
No package checks or simulation reruns were needed for the register edit.
