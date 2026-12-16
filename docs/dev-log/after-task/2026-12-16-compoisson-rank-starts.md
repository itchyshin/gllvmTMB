# Training starts for COM-Poisson with two loading axes

## Goal

Check whether a deterministic spread of starting loading signs helps
the COM-Poisson optimizer find a higher training likelihood.

## Implemented

Private work in progress. The original package grid remains a
separate baseline.

## Mathematical contract

Every start fits the same two-source rate likelihood and uses the
same measured training counts. Altering the initial loading signs
changes initial covariance, while the fitted covariance and score
remain defined by the same model. Held responses enter only the
prediction calculation after fitting.

## Files changed

Pending.

## Checks run

Pending.

## Tests of the tests

Pending.

## Consistency audit

The named family, complete fold interface, and normalized compiled
objective retain their existing inputs.

## What did not go smoothly

Both baseline starts at rank `(1,1)` on fold 1 reach a locally
qualified training solution below the independently fitted reference.

## Team learning

Pending.

## Known limitations

A more varied set of local starts still requires separate numerical
qualification before a paired package comparison.

## Next actions

Check the prespecified starts using measured training counts, then
verify any adopted policy across the complete grid.
