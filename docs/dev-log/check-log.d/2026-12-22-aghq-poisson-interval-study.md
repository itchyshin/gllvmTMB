# Rank-one Poisson AGHQ interval validation

The 1,200-panel study finished on Totoro with 2,400 successful method exits and zero timeouts. AGHQ returned 1,200 evaluable primary intervals and Laplace returned 1,173. All 12 targeted direct-integration comparisons passed. The AGHQ proposal gate failed in the 800-site zero-variance and moderate-variance groups. See the [study report](../after-task/2026-12-22-aghq-poisson-interval-study.md).

The study used gllvmTMB aeb816c19d494d151999db9a16948791339e4432. The Julia rank merge 8654117232d91a45792e9627299c2eec14f95abf is also reachable from its main branch. Totoro retains the frozen inputs and outputs under `~/aghq-rank1-interval-aeb816c19`. The local receipt bundle contains the copied method outputs, audit logs and SHA-256 manifests.

```sh
python3 summarize.py validation validation
python3 select-audits.py validation
python3 assess-gates.py validation-summary.json selection-final.json audit-results.jsonl
rg -n 'AGHQ-POIS-01' docs/design/35-validation-debt-register.md
```

The local replay reproduced the summary, selected audits and gate results. The register row is partial and describes descriptive profiling. Package checks and pkgdown were outside this evidence-only study.
