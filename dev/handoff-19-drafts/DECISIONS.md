# Maintainer decisions on open issues (answered in the cloud session, 30-31 Dec 2026)

All answers took the recommended option. "Unchecked" marks questions whose facts had one agent pass only:
verify before acting on them.

## DRModels.jl
- 2168 boundary status and keep fixed-effect SEs: match drmTMB (only if no Codex-held file is needed; src/inference.jl is now held)
- 2159 Student-t slope: add a second start, keep the higher likelihood
- 1354 LogNormal predict_parameters mu: log scale now, despite the 20 November hold; NEWS note (open PR 1920/1423)
- 1970 row order: refuse proven mismatches; otherwise accept and say to verify (open PR 2030)
- 940, 1453: close both; hurdle Poisson random intercept to 2175; small issue for the REML case
- 1770: split the remaining cap off and close (the 11 October decision to keep the limits stands)
- 1793: accept the documented limits and close
- 2151: park bootstrap-calibrated intervals
- 1962 1968 1973 2026 2031 2043 2055 2061 2067 2108 2132: Codex publishes its parity code when green, then close
- 2029: document and close
- 2090: no TimeZones dependency; document UTC and close
- 1991 2018 2069 2129: standing rule, refusals allowed only under rule=:drmtmb, naming the working Julia call
- 1792: ON HOLD. Later check: fitted() and residuals() already match drmTMB; only an internal field and row layout differ. Awaiting reconfirmation.
- 2033: document the sort-order difference and close
- 2136: corpair, mvbind, zerocorr all experimental

## GLLVModels.jl
- 2348 ZIB all-zero species: warn and converged=false
- 2324 constant trait with has_diag: converged=false when the model can fit the constant; no refusal
- 780: other Wald routes refuse non-converged fits, then close
- 503 2353 736: fix optimiser searches; keep the new answer only if the log-likelihood is higher
- 936: refuse unknown bridge options (merge PR 1341)
- 1006: close as a limit shared with R
- 1164: after PR 2277, refuse clearly and document; add methods when needed
- 834: close; point estimate is enough
- 2354 869: close (rare or speculative)
- 829 945: close both

## drmTMB
- 570: one time-boxed retry from the mean-only fit on a synthetic copy, then close if it fails
- 2027: confirm rho12 = ~ 0 works with the tree term, then close as not planned
- 2231: merge PR 2253, close PR 2233
- 2153: a documented restart recipe is enough; close
- 963: close; new issue only when someone needs more
- 2303: wait

## gllvmTMB (second fact check finished 31 Dec; only 2049 changed)
- 2049: ON HOLD. Answered 'no automatic refit at 3+ factors; warn', but a later fact check advised keeping the refit and adding a message first. Awaiting reconfirmation.
- 2323 2324: accept PR 2327's rule; update the two failing tests with a written reason
- 2293 2326: merge PR 2311 (default restart count unchanged); document the negative binomial case
- 872: polishing step opt-in (PR 2331)
- 929 930: base R is enough; close 929, narrow 930 to binomial and phylogenetic slopes
- 1951: keep the warning; close the issue and PR 2253
- 1924: return NA limits (PR 2205 after rebase)
- 1020: approve PR 1832 once CI passes
- 1330: Poisson-only first step after rerunning the 50-dataset cells with PR 2227; new issue for the rest
- 1133: after PR 2246, close labelled "not calibrated"; coverage under 349
- 1277: deprecation warning only where a replacement exists; names stay until at least 1.0
- 346 349: close 346 into 349; one-page costed plan before more runs
- 1933: revive PR 2228's 2% boundary rule
- 488: close as audited; one new issue for the gaps
- 1097 935: close as not planned
- 347: close as superseded
- 1247: merge the existing slice and close
- 2063: close; two-fit mapping counts as parity, negative binomial recorded as a gap
- 2191: short dated caution in help, then close
- 1138: leave equalto out permanently with its warning
- 2143: inventory and compatibility plan only
- 2187: merge PR 2199; document that the flag can be unstable (later check also suggests warning when an excluded rank scored better)
- 1725 1740: trim PR 1851 to the tolerance change, keep 4 healthy starts, re-enable the CI test
- 1728: accept PR 2229's default; update the two stale evidence rows
- 1176: move the two studies to a new issue, then close after the text fixes
