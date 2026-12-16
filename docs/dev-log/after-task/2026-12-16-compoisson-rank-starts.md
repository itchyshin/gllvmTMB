# Training starts for COM-Poisson with two loading axes

## Goal

Check whether a deterministic third start helps the named blocked
COM-Poisson comparison find a higher training likelihood.

## Implemented

The private fit appends a start with exponent 1.1, variance
scale 0.8 and alternating signs on the right loading column
when both sources have rank one. It retains the original two
starts. Every candidate chooses among qualified attempts by
training likelihood. The held data enter after that choice.

When every start fails, the fold message now retains the reason
from each attempt. The candidate and its failed fold remain in
the comparison table.

## Files and checks

`R/compoisson-rank-fit.R` and `tests/testthat/test-compoisson-rank-fit.R`
implement and check the alternate start and retained reasons.
Revision `0596be5dc` passed 41 focused assertions, then scored all
16 folds on the clade fixture. The selected pair was `(0,0)` with
an identical 1,144-count refit to the original package trial.
Revision `ad5701e82` passed 47 assertions, including mocked
failures with all three reasons. The exact compiled library
was reused after checking the native source diff and DLL hash.

The direct replay of rank `(1,1)` fold 1 retained all three
raw and refined attempts. The alternate start improved training
log likelihood by 0.284 and the held score by 1.63026. The
separately fitted dense score agreed within `4.16e-9`. The
maximum comparison gap was `6.54e-7` at rank `(1,0)` fold 3.
Astra 6.3 High independently reconciled the exact folds, results,
accepted training step and full refit.

## Remaining work

The third start was chosen after inspecting a lower training
optimum in the baseline grid. The revised run measures
sensitivity to the new starting policy. The Julia baseline has
three gradient failures; the paired claim and tutorial remain
open. Boundary information criteria require separate evidence.

## Full R fitting shortcut

The archived shortcut at `ad5701e82` completed in 239.1 seconds.
All five data tables match the explicit grid byte for byte,
including the failed-fold message field, the selected rank and
all parameters of the 1,144-count refit. Astra checked the source
delta and outputs independently. The checked source difference
is confined to the all-starts-failed message and its test.
