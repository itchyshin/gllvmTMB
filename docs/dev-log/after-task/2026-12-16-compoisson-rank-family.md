# COM-Poisson family marker for named rank selection

## Goal

Expose the verified two-source COM-Poisson blocked rank comparison
through an exported R constructor.

## Implemented

Pending private package checks.

## Mathematical contract

The predictor is the log rate. Each training fold estimates one
dispersion exponent shared by the traits. The held log score is the
joint Laplace log likelihood minus the training log likelihood at the
same fitted parameters. The named sources retain their diagonal
variances at rank zero.

## Files changed

Pending.

## Checks run

The source baseline is the reviewed internal named selector. Its
earlier four-fold comparison is recorded in the package objective
check log. The running multi-candidate comparison uses a frozen
installation of that earlier branch.

## Tests of the tests

Pending.

## Consistency audit

Pending.

## What did not go smoothly

Pending.

## Team learning

Pending.

## Known limitations

This constructor is scoped to the named blocked-CV route. The
ordinary family fit and information-criterion selection are outside
this route. Neither private package branch has been published.

## Next actions

Generate the help and namespace, then verify the installed family
and the selected fit interface.
